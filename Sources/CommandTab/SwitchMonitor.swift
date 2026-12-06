import AppKit
import ApplicationServices
import Carbon.HIToolbox
import CoreGraphics

// The tap and the delayed checks run on the main run loop.
final class SwitchMonitor {
    var onDiagnostic: ((String) -> Void)?

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var commandOrigin: pid_t?
    private var origin: pid_t?
    private var releaseCheck: Timer?
    private var pending: DispatchWorkItem?
    private let workspace = NSWorkspace.shared
    private let restorer = WindowRestorer()

    func start() -> Bool {
        if let tap, CGEvent.tapIsEnabled(tap: tap) { return true }
        stop()

        let events: [CGEventType] = [.keyDown, .flagsChanged, .leftMouseDown, .rightMouseDown, .otherMouseDown]
        let mask = events.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        guard let tap = makeTap(at: .cghidEventTap, mask: mask)
                ?? makeTap(at: .cgSessionEventTap, mask: mask),
              let source = CFMachPortCreateRunLoopSource(nil, tap, 0) else { return false }

        self.tap = tap
        self.source = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return CGEvent.tapIsEnabled(tap: tap)
    }

    private func makeTap(at location: CGEventTapLocation, mask: CGEventMask) -> CFMachPort? {
        CGEvent.tapCreate(
            tap: location, place: .headInsertEventTap, options: .listenOnly,
            eventsOfInterest: mask, callback: { _, type, event, context in
                if let context {
                    Unmanaged<SwitchMonitor>.fromOpaque(context).takeUnretainedValue()
                        .receive(type, event)
                }
                return Unmanaged.passUnretained(event)
            }, userInfo: Unmanaged.passUnretained(self).toOpaque()
        )
    }

    func stop() {
        cancel()
        if let tap { CFMachPortInvalidate(tap) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        tap = nil
        source = nil
    }

    private func receive(_ type: CGEventType, _ event: CGEvent) {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            cancel()
            if let tap, AXIsProcessTrusted() { CGEvent.tapEnable(tap: tap, enable: true) }
        case .keyDown:
            let key = event.getIntegerValueField(.keyboardEventKeycode)
            if key == kVK_Tab, event.flags.contains(.maskCommand),
               event.flags.intersection([.maskControl, .maskAlternate]).isEmpty {
                beginSelection()
            } else if origin != nil && [kVK_Escape, kVK_ANSI_Q, kVK_ANSI_H].contains(Int(key)) {
                cancel()
                onDiagnostic?("⌘Tab cancelado.")
            }
        case .flagsChanged:
            if event.flags.contains(.maskCommand) {
                commandOrigin = commandOrigin ?? workspace.frontmostApplication?.processIdentifier
            } else {
                finishSelection()
            }
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            cancel()
        default:
            break
        }
    }

    private func beginSelection() {
        guard origin == nil,
              let app = commandOrigin ?? workspace.frontmostApplication?.processIdentifier else { return }
        pending?.cancel()
        pending = nil
        origin = app
        onDiagnostic?("⌘Tab detectado. Aguardando soltar ⌘.")
        let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in
            let state = CGEventSourceStateID.hidSystemState
            if !CGEventSource.keyState(state, key: CGKeyCode(kVK_Command)),
               !CGEventSource.keyState(state, key: CGKeyCode(kVK_RightCommand)) {
                self?.finishSelection()
            }
        }
        releaseCheck = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func finishSelection() {
        commandOrigin = nil
        releaseCheck?.invalidate()
        releaseCheck = nil
        guard let origin else { return }
        self.origin = nil
        onDiagnostic?("⌘Tab confirmado. Aguardando o aplicativo selecionado.")
        checkSelection(from: origin, attempts: 12)
    }

    private func cancel() {
        commandOrigin = nil
        releaseCheck?.invalidate()
        releaseCheck = nil
        origin = nil
        pending?.cancel()
        pending = nil
    }

    private func checkSelection(from origin: pid_t, attempts: Int, target: pid_t? = nil) {
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.pending = nil
            guard AXIsProcessTrusted() else { return }
            if let app = self.workspace.frontmostApplication, app.processIdentifier != origin {
                if let target, app.processIdentifier != target {
                    self.onDiagnostic?("⌘Tab · Outro aplicativo assumiu o foco antes da restauração.")
                    return
                }
                guard app.activationPolicy == .regular else {
                    self.onDiagnostic?("⌘Tab · O aplicativo selecionado não tem janelas de uso normal.")
                    return
                }
                let result = self.restorer.restoreWindow(for: app)
                if result.needsRetry && attempts > 1 {
                    self.checkSelection(from: origin, attempts: attempts - 1, target: app.processIdentifier)
                } else {
                    self.onDiagnostic?("⌘Tab · \(app.localizedName ?? "Aplicativo"): \(result.rawValue)")
                }
            } else if attempts > 1 {
                self.checkSelection(from: origin, attempts: attempts - 1)
            } else {
                self.onDiagnostic?("⌘Tab detectado. Nenhuma troca de aplicativo foi confirmada.")
            }
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(60), execute: work)
    }
}
