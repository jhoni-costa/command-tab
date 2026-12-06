import AppKit
import ApplicationServices

struct WindowRestorer {
    enum Result: String {
        case restored = "Janela restaurada."
        case alreadyOpen = "O aplicativo já tem uma janela desminimizada."
        case noWindow = "O aplicativo não expõe nenhuma janela padrão."
        case unavailable = "O aplicativo não informou o estado das janelas à Acessibilidade."
        case focusChanged = "Outro aplicativo assumiu o foco antes da restauração."
        case refused = "O aplicativo não aceitou a restauração pela Acessibilidade."

        var needsRetry: Bool {
            self == .noWindow || self == .unavailable || self == .focusChanged
        }
    }

    func restoreWindow(for app: NSRunningApplication) -> Result {
        let target = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(target, 0.15)

        guard let windows: [AXUIElement] = attribute(kAXWindowsAttribute, of: target) else {
            return .unavailable
        }

        var minimizedWindows: [AXUIElement] = []
        for window in windows {
            guard let state = windowState(for: window) else { continue }
            guard let minimized = state.minimized else {
                return .unavailable
            }
            guard minimized else { return .alreadyOpen }
            minimizedWindows.append(window)
        }
        guard let first = minimizedWindows.first else { return .noWindow }

        let main: AXUIElement? = attribute(kAXMainWindowAttribute, of: target)
        let window = main.flatMap { main in
            minimizedWindows.first { CFEqual($0, main) }
        } ?? first

        guard app.isActive else { return .focusChanged }
        guard AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanFalse) == .success
        else { return .refused }

        if app.isActive {
            AXUIElementPerformAction(window, kAXRaiseAction as CFString)
        }
        return .restored
    }

    func pickerWindows(for app: NSRunningApplication, focusedPID: pid_t?, terminalTabs: TerminalTabs) -> [PickerWindow] {
        let target = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(target, 0.12)
        guard let windows: [AXUIElement] = attribute(kAXWindowsAttribute, of: target) else { return [] }
        let focused: AXUIElement? = app.processIdentifier == focusedPID
            ? attribute(kAXFocusedWindowAttribute, of: target) ?? attribute(kAXMainWindowAttribute, of: target)
            : nil
        let candidates: [PickerWindow] = windows.compactMap { window in
            guard let state = windowState(for: window) else { return nil }
            let title: String? = attribute(kAXTitleAttribute, of: window)
            let cleanTitle = title?.trimmingCharacters(in: .whitespacesAndNewlines)
            return PickerWindow(
                application: app, element: window,
                title: cleanTitle.flatMap { $0.isEmpty ? nil : $0 } ?? "Janela sem título",
                minimized: state.minimized ?? false,
                focused: focused.map { CFEqual(window, $0) } ?? false
            )
        }
        return terminalTabs.isTerminal(app) ? terminalTabs.group(candidates, for: app) : candidates
    }

    enum FocusResult {
        case focused
        case failed(String)
        case cancelled

        var message: String {
            switch self {
            case .focused: "A janela selecionada está em foco."
            case .failed(let reason): reason
            case .cancelled: "Seleção cancelada."
            }
        }
    }

    @MainActor
    func focus(_ window: PickerWindow) async -> FocusResult {
        let app = window.application
        guard AXIsProcessTrusted() else { return .failed("Acessibilidade indisponível.") }
        guard !app.isTerminated else { return .failed("O aplicativo foi encerrado.") }

        let target = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(target, 0.15)
        if app.isHidden { app.unhide() }

        let currentMinimized: Bool? = attribute(kAXMinimizedAttribute, of: window.element)
        let wasMinimized = currentMinimized ?? window.minimized
        if wasMinimized {
            let result = AXUIElementSetAttributeValue(window.element, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
            guard result == .success || result == .cannotComplete else {
                return .failed("O aplicativo recusou desminimizar a janela (AX \(result.rawValue)).")
            }
            try? await Task.sleep(for: .milliseconds(150))
        }

        var isMinimized = wasMinimized
        var requestedFocus = false
        for attempt in 0..<8 {
            guard !Task.isCancelled else { return .cancelled }
            guard AXIsProcessTrusted(), !app.isTerminated else { return .failed("O acesso à janela foi interrompido.") }
            let minimized: Bool? = attribute(kAXMinimizedAttribute, of: window.element)
            isMinimized = minimized ?? isMinimized

            if !isMinimized {
                let current: AXUIElement? = attribute(kAXFocusedWindowAttribute, of: target)
                if app.isActive, let current, CFEqual(current, window.element) { return .focused }

                // Let the Dock finish restoring the window before requesting focus.
                if !requestedFocus || attempt == 3 || attempt == 6 {
                    requestedFocus = true
                    if !app.isActive,
                       AXUIElementSetAttributeValue(target, kAXFrontmostAttribute as CFString, kCFBooleanTrue) != .success {
                        if #available(macOS 14.0, *) {
                            app.activate()
                        } else {
                            app.activate(options: [.activateIgnoringOtherApps])
                        }
                    }
                    AXUIElementSetAttributeValue(window.element, kAXMainAttribute as CFString, kCFBooleanTrue)
                    AXUIElementPerformAction(window.element, kAXRaiseAction as CFString)
                }
            } else if attempt == 3 {
                AXUIElementSetAttributeValue(window.element, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
            }
            try? await Task.sleep(for: .milliseconds(100))
        }

        guard !Task.isCancelled else { return .cancelled }
        if isMinimized { return .failed("A janela continuou minimizada após a solicitação.") }
        if !app.isActive { return .failed("O aplicativo não assumiu o foco após a seleção.") }
        return .failed("O aplicativo ficou ativo, mas não confirmou o foco da janela escolhida.")
    }

    private struct WindowState {
        let minimized: Bool?
    }

    private func windowState(for window: AXUIElement) -> WindowState? {
        let subrole: String? = attribute(kAXSubroleAttribute, of: window)
        let role: String? = subrole == nil ? attribute(kAXRoleAttribute, of: window) : nil
        let minimized: Bool? = attribute(kAXMinimizedAttribute, of: window)
        guard Self.isSwitchableWindow(subrole: subrole, role: role, minimized: minimized) else { return nil }
        return WindowState(minimized: minimized)
    }

    private static func isSwitchableWindow(subrole: String?, role: String?, minimized: Bool?) -> Bool {
        switch subrole {
        case kAXStandardWindowSubrole:
            return true
        case kAXDialogSubrole:
            // Safari can change the subrole of a regular window while it is in the Dock.
            return minimized == true
        case nil:
            return role == kAXWindowRole
        default:
            return false
        }
    }

    private func attribute<Value>(_ name: String, of element: AXUIElement) -> Value? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value as? Value
    }
}
