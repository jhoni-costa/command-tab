import AppKit
import ApplicationServices
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let monitor = SwitchMonitor()
    private let picker = WindowPicker()
    private lazy var pickerShortcut = PickerShortcutMonitor(picker: picker)
    private let alternateHotKey = AlternateHotKey()
    private let recentApplications = RecentApplications()
    private let restorer = WindowRestorer()
    private let settings = SettingsState()
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private var settingsWindow: NSWindow?
    private var timer: Timer?
    private var activationTask: Task<Void, Never>?
    private var testTask: Task<Void, Never>?
    private var paused = false
    private var lastMenuStatus: String?
    private let shortcutPreference = "switchingShortcut"

    func applicationDidFinishLaunching(_ notification: Notification) {
        let preferences = UserDefaults.standard
        if let stored = preferences.string(forKey: shortcutPreference),
           let shortcut = SwitchingShortcut(rawValue: stored),
           shortcut != .system || preferences.bool(forKey: "hasWindowPicker") {
            settings.shortcut = shortcut
        }
        preferences.set(true, forKey: "hasWindowPicker")
        preferences.set(settings.shortcut.rawValue, forKey: shortcutPreference)
        recentApplications.onActivation = { [weak self] app in
            self?.restoreAfterActivation(app)
        }
        recentApplications.start()
        alternateHotKey.onRelease = { [weak self] in self?.activatePrevious(isTest: false) }
        monitor.onDiagnostic = { [weak self] message in self?.settings.lastAttempt = message }
        picker.onDiagnostic = { [weak self] message in self?.settings.lastAttempt = message }

        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "macwindow", accessibilityDescription: "Command Tab")
            button.toolTip = "Command Tab"
        }

        refresh()
        showSettings()
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        refresh()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        timer?.invalidate()
        testTask?.cancel()
        activationTask?.cancel()
        monitor.stop()
        pickerShortcut.stop()
        alternateHotKey.stop()
        recentApplications.stop()
    }

    @objc private func showSettings() {
        refresh()
        if settingsWindow == nil {
            let view = SettingsView(
                state: settings,
                openAccessibility: { [weak self] in self?.openAccessibility() },
                requestAccessibility: { [weak self] in self?.requestAccessibility() },
                reopenApplication: { [weak self] in self?.reopenApplication() },
                updateShortcut: { [weak self] shortcut in self?.updateShortcut(shortcut) },
                refresh: { [weak self] in self?.refresh() },
                testRestoration: { [weak self] in self?.activatePrevious(isTest: true) },
                revealApplication: {
                    NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
                }
            )
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 660, height: 600),
                styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false
            )
            window.title = "Ajustes do Command Tab"
            window.contentViewController = NSHostingController(rootView: view)
            window.isReleasedWhenClosed = false
            window.hidesOnDeactivate = false
            window.center()
            settingsWindow = window
        }

        if #available(macOS 14.0, *) {
            NSApp.activate()
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    private func refresh() {
        let accessibility = AXIsProcessTrusted()
        if settings.accessibility != accessibility { settings.accessibility = accessibility }

        if accessibility, !paused, settings.shortcut.pickerModifier != nil {
            picker.rememberFrontmostTerminal()
        }

        let nativeMode = settings.shortcut == .system
        let pickerModifier = settings.shortcut.pickerModifier
        if paused || !accessibility || pickerModifier == nil { pickerShortcut.stop() }
        if paused || !accessibility || !nativeMode { monitor.stop() }
        if paused || !accessibility || settings.shortcut.keyCode == nil { alternateHotKey.stop() }

        let status: String
        if paused {
            status = "Pausado"
        } else if !accessibility {
            status = "Aguardando Acessibilidade"
        } else if let pickerModifier {
            status = pickerShortcut.start(pickerModifier)
                ? "Ativo · Seletor de janelas" : "O macOS não iniciou o atalho do seletor."
        } else if settings.shortcut == .activation {
            status = "Ativo · Ao ativar um aplicativo"
        } else if let keyCode = settings.shortcut.keyCode {
            status = alternateHotKey.start(keyCode: keyCode)
                ? "Ativo" : "Atalho indisponível. Selecione outra combinação."
        } else {
            status = monitor.start() ? "Ativo" : "O macOS não iniciou o monitor de teclado."
        }

        if settings.monitorStatus != status { settings.monitorStatus = status }
        guard status != lastMenuStatus else { return }
        lastMenuStatus = status

        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: status, action: nil, keyEquivalent: ""))
        let pickerItem = NSMenuItem(title: "Mostrar seletor de janelas…", action: #selector(showPicker), keyEquivalent: "")
        pickerItem.target = self
        menu.addItem(pickerItem)
        addItem("Ajustes…", action: #selector(showSettings), to: menu)
        menu.addItem(.separator())
        addItem(paused ? "Retomar" : "Pausar", action: #selector(togglePause), to: menu)
        addItem("Encerrar Command Tab", action: #selector(NSApplication.terminate(_:)), to: menu, target: NSApp)
        statusItem.menu = menu
    }

    @objc private func showPicker() {
        if AXIsProcessTrusted() { picker.openFromMenu() } else { showSettings() }
    }

    private func addItem(_ title: String, action: Selector, to menu: NSMenu, target: AnyObject? = nil) {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = target ?? self
        menu.addItem(item)
    }

    private func requestAccessibility() {
        guard !AXIsProcessTrusted() else { return }
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
        AXIsProcessTrustedWithOptions(options as CFDictionary)
    }

    private func openAccessibility() {
        let path = "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Accessibility"
        if let url = URL(string: path) {
            NSWorkspace.shared.open(url)
        }
    }

    private func reopenApplication() {
        guard !settings.reopening else { return }
        settings.reopening = true
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { [weak self] app, _ in
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.settings.reopening = false
                if let app, app.processIdentifier != ProcessInfo.processInfo.processIdentifier {
                    NSApp.terminate(nil)
                } else {
                    self.settings.lastAttempt = "O macOS não reabriu o app. Encerre pelo ícone da barra de menus e abra o pacote novamente."
                }
            }
        }
    }

    private func updateShortcut(_ shortcut: SwitchingShortcut) {
        settings.shortcut = shortcut
        pickerShortcut.stop()
        picker.cancel()
        alternateHotKey.stop()
        testTask?.cancel()
        activationTask?.cancel()
        UserDefaults.standard.set(shortcut.rawValue, forKey: shortcutPreference)
        refresh()
    }

    private func restoreAfterActivation(_ app: NSRunningApplication) {
        guard settings.shortcut == .activation, !paused, testTask == nil else { return }
        activationTask?.cancel()
        guard AXIsProcessTrusted(), app.activationPolicy == .regular,
              app != NSRunningApplication.current else { return }

        let name = app.localizedName ?? "Aplicativo"
        settings.lastAttempt = "Ativação de \(name) detectada."
        activationTask = Task { [weak self] in
            guard let self else { return }
            var outcome = WindowRestorer.Result.focusChanged
            for _ in 0..<12 {
                try? await Task.sleep(for: .milliseconds(60))
                guard !Task.isCancelled, AXIsProcessTrusted(), !app.isTerminated else { return }
                if app.isActive {
                    outcome = self.restorer.restoreWindow(for: app)
                    if !outcome.needsRetry { break }
                }
            }
            self.settings.lastAttempt = "Ativação · \(name): \(outcome.rawValue)"
        }
    }

    private func activatePrevious(isTest: Bool) {
        guard testTask == nil, AXIsProcessTrusted(),
              isTest || (!paused && settings.shortcut.keyCode != nil) else { return }
        let current = NSWorkspace.shared.frontmostApplication
        guard let target = recentApplications.previous(excluding: current) else {
            settings.lastAttempt = "Abra outro aplicativo e tente novamente."
            return
        }

        let activated: Bool
        if #available(macOS 14.0, *) {
            if NSApp.isActive {
                NSApp.yieldActivation(to: target)
                activated = target.activate(from: .current)
            } else {
                activated = target.activate()
            }
        } else {
            activated = target.activate(options: [.activateIgnoringOtherApps])
        }
        guard activated else {
            settings.lastAttempt = "O macOS não aceitou a ativação do aplicativo anterior."
            return
        }

        activationTask?.cancel()
        settings.checkingRestoration = true
        settings.lastAttempt = "Aguardando a ativação de \(target.localizedName ?? "aplicativo")…"
        testTask = Task { [weak self] in
            guard let self else { return }
            defer {
                self.settings.checkingRestoration = false
                self.testTask = nil
            }
            for _ in 0..<12 {
                try? await Task.sleep(for: .milliseconds(60))
                guard !Task.isCancelled, AXIsProcessTrusted() else { return }
                if target.isActive {
                    let outcome = self.restorer.restoreWindow(for: target)
                    self.settings.lastAttempt = "\(target.localizedName ?? "Aplicativo"): \(outcome.rawValue)"
                    return
                }
            }
            self.settings.lastAttempt = "O aplicativo anterior não chegou ao primeiro plano."
        }
    }

    @objc private func togglePause() {
        paused.toggle()
        picker.cancel()
        testTask?.cancel()
        activationTask?.cancel()
        refresh()
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { app.run() }
}
