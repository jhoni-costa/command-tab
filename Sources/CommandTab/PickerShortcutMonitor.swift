import Carbon.HIToolbox
import CoreGraphics
import Foundation

/// An active tap consumes only the configured chord and navigation while its session is open.
@MainActor
final class PickerShortcutMonitor {
    enum Modifier: Equatable {
        case command, option

        var flag: CGEventFlags { self == .command ? .maskCommand : .maskAlternate }
        var keys: [Int] { self == .command ? [kVK_Command, kVK_RightCommand] : [kVK_Option, kVK_RightOption] }
    }

    private let picker: WindowPicker
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var modifier: Modifier?
    private var releaseTimer: Timer?
    private var consumedKeys: Set<Int64> = []

    init(picker: WindowPicker) { self.picker = picker }

    func start(_ modifier: Modifier) -> Bool {
        if let tap, self.modifier == modifier, CGEvent.tapIsEnabled(tap: tap) { return true }
        stop()
        let events: [CGEventType] = [.keyDown, .keyUp, .flagsChanged]
        let mask = events.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: mask, callback: { _, type, event, context in
                guard let context else { return Unmanaged.passUnretained(event) }
                let monitor = Unmanaged<PickerShortcutMonitor>.fromOpaque(context).takeUnretainedValue()
                let consumed = MainActor.assumeIsolated { monitor.receive(type, event: event) }
                return consumed ? nil : Unmanaged.passUnretained(event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ), let source = CFMachPortCreateRunLoopSource(nil, tap, 0) else { return false }

        self.tap = tap
        self.source = source
        self.modifier = modifier
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return CGEvent.tapIsEnabled(tap: tap)
    }

    func stop() {
        if tap != nil { picker.cancel() }
        clearSession()
        if let tap { CFMachPortInvalidate(tap) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        tap = nil
        source = nil
        modifier = nil
    }

    private func receive(_ type: CGEventType, event: CGEvent) -> Bool {
        guard let modifier else { return false }
        let key = event.getIntegerValueField(.keyboardEventKeycode)
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            clearSession()
            picker.cancel()
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
        case .flagsChanged:
            if releaseTimer != nil, !event.flags.contains(modifier.flag) { finish() }
        case .keyDown:
            let flags = event.flags.intersection([.maskCommand, .maskAlternate, .maskControl, .maskShift])
            if key == kVK_Tab, flags.subtracting(.maskShift) == modifier.flag {
                let direction = flags.contains(.maskShift) ? -1 : 1
                DispatchQueue.main.async { [weak self] in self?.picker.advance(by: direction) }
                if releaseTimer == nil { pollRelease(for: modifier) }
            } else if picker.isOpen || releaseTimer != nil {
                switch key {
                case Int64(kVK_Escape):
                    stopReleaseTimer()
                    DispatchQueue.main.async { [weak self] in self?.picker.cancel() }
                case Int64(kVK_Return), Int64(kVK_ANSI_KeypadEnter):
                    finish()
                case Int64(kVK_LeftArrow), Int64(kVK_RightArrow):
                    let direction = key == kVK_LeftArrow ? -1 : 1
                    DispatchQueue.main.async { [weak self] in self?.picker.advance(by: direction) }
                default:
                    return false
                }
            } else {
                return false
            }
            consumedKeys.insert(key)
            return true
        case .keyUp:
            return consumedKeys.remove(key) != nil
        default:
            break
        }
        return false
    }

    private func pollRelease(for modifier: Modifier) {
        let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if !modifier.keys.contains(where: { CGEventSource.keyState(.hidSystemState, key: CGKeyCode($0)) }) {
                    self.finish()
                }
            }
        }
        releaseTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func finish() {
        stopReleaseTimer()
        DispatchQueue.main.async { [weak self] in self?.picker.confirm() }
    }

    private func stopReleaseTimer() {
        releaseTimer?.invalidate()
        releaseTimer = nil
    }

    private func clearSession() {
        stopReleaseTimer()
        consumedKeys.removeAll()
    }
}
