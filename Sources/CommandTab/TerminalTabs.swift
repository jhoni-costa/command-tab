import AppKit
import ApplicationServices

/// Accessed on the window catalog queue. AX element equality is scoped to the running Terminal process.
final class TerminalTabs: @unchecked Sendable {
    private struct Group {
        let window: AXUIElement
        let tabGroup: AXUIElement
        let titles: Set<String>
        let frame: CGRect?
    }

    private weak var owner: NSRunningApplication?
    private var remembered: [Group] = []

    func isTerminal(_ app: NSRunningApplication) -> Bool {
        app.bundleIdentifier == "com.apple.Terminal"
    }

    func group(_ windows: [PickerWindow], for app: NSRunningApplication) -> [PickerWindow] {
        if owner != app {
            owner = app
            remembered.removeAll()
        }
        let live = windows.compactMap(observe)
        remembered = remembered.filter { old in
            windows.contains { CFEqual($0.element, old.window) && $0.minimized }
                && !live.contains { CFEqual($0.window, old.window) }
        } + live
        guard windows.count > 1, !remembered.isEmpty else { return windows }

        var representatives: [Int: Int] = [:]
        var result: [PickerWindow] = []
        for window in windows {
            let own = remembered.first { CFEqual($0.window, window.element) }
            let match: Group?
            if let own {
                match = own
            } else if window.minimized, let bounds = frame(window.element) {
                let possible = remembered.filter { $0.frame == bounds && $0.titles.contains(window.title) }
                let sameTitle = windows.filter { $0.minimized && $0.title == window.title && frame($0.element) == bounds }
                match = possible.count == 1 && sameTitle.count == 1 ? possible.first : nil
            } else {
                match = nil
            }
            guard let match, let key = remembered.firstIndex(where: { CFEqual($0.tabGroup, match.tabGroup) }) else {
                result.append(window)
                continue
            }
            if let index = representatives[key] {
                let selected = remembered[key].window
                if window.focused || (!result[index].focused && CFEqual(window.element, selected)) {
                    result[index] = window
                }
            } else {
                representatives[key] = result.count
                result.append(window)
            }
        }
        return result
    }

    private func observe(_ window: PickerWindow) -> Group? {
        let children: [AXUIElement] = attribute(kAXChildrenAttribute, window.element) ?? []
        guard let group = children.first(where: {
            let role: String? = attribute(kAXRoleAttribute, $0)
            return role == kAXTabGroupRole
        }) else { return nil }
        let tabs: [AXUIElement] = attribute(kAXTabsAttribute, group) ?? attribute(kAXChildrenAttribute, group) ?? []
        guard tabs.count > 1 else { return nil }
        let titles = Set(tabs.compactMap { tab -> String? in
            let title: String? = attribute(kAXTitleAttribute, tab)
            return title?.trimmingCharacters(in: .whitespacesAndNewlines)
        })
        return Group(window: window.element, tabGroup: group, titles: titles, frame: frame(window.element))
    }

    private func frame(_ window: AXUIElement) -> CGRect? {
        guard let position: AXValue = attribute(kAXPositionAttribute, window),
              let size: AXValue = attribute(kAXSizeAttribute, window) else { return nil }
        var origin = CGPoint.zero
        var dimensions = CGSize.zero
        guard AXValueGetValue(position, .cgPoint, &origin), AXValueGetValue(size, .cgSize, &dimensions),
              dimensions.width > 0, dimensions.height > 0 else { return nil }
        return CGRect(origin: origin, size: dimensions)
    }

    private func attribute<Value>(_ name: String, _ element: AXUIElement) -> Value? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value as? Value
    }
}
