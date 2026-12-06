import AppKit
import ApplicationServices

/// Accessed on the window catalog queue. AX element equality is scoped to the running Terminal process.
final class TerminalTabs: @unchecked Sendable {
    private struct Group {
        let window: AXUIElement
        let tabGroup: AXUIElement
        let titles: [String]
        let frame: CGRect?
    }

    private var owner: NSRunningApplication?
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
        let bounds = windows.map { $0.minimized ? frame($0.element) : nil }
        remembered = remembered.filter { old in
            !live.contains { CFEqual($0.window, old.window) || CFEqual($0.tabGroup, old.tabGroup) }
                && windows.indices.contains { index in
                    let window = windows[index]
                    return window.minimized && (CFEqual(window.element, old.window)
                        || (bounds[index] != nil && bounds[index] == old.frame && old.titles.contains(window.title)))
                }
        } + live
        guard windows.count > 1 else { return windows }

        let keys = remembered.indices.filter { index in
            !remembered[..<index].contains { CFEqual($0.tabGroup, remembered[index].tabGroup) }
        }
        let owners = windows.map { window in
            keys.first { key in
                remembered.contains {
                    CFEqual($0.tabGroup, remembered[key].tabGroup) && CFEqual($0.window, window.element)
                }
            }
        }
        let inferred = windows.indices.map { index -> Int? in
            guard owners[index] == nil, let frame = bounds[index] else { return nil }
            let matches = keys.filter { key in
                remembered[key].frame == frame && remembered[key].titles.contains(windows[index].title)
            }
            return matches.count == 1 ? matches.first : nil
        }
        var membership = owners
        for key in keys {
            var available = remembered[key].titles
            for index in windows.indices where owners[index] == key {
                if let slot = available.firstIndex(of: windows[index].title) {
                    available.remove(at: slot)
                }
            }
            // Preserve separate windows if the candidates exceed the slots reported by the tab bar.
            let candidates = windows.indices.filter { inferred[$0] == key }
            let byTitle = Dictionary(grouping: candidates, by: { windows[$0].title })
            for (title, indices) in byTitle where indices.count <= available.filter({ $0 == title }).count {
                for index in indices { membership[index] = key }
            }
        }

        mergeSharedMinimizeButtons(windows, membership: &membership)
        var representatives: [Int: Int] = [:]
        var result: [PickerWindow] = []
        for (position, window) in windows.enumerated() {
            guard let key = membership[position] else {
                result.append(window)
                continue
            }
            if let index = representatives[key] {
                let selected = remembered.indices.contains(key) ? remembered[key].window : nil
                if window.focused || (!result[index].focused && selected.map { CFEqual(window.element, $0) } == true) {
                    result[index] = window
                }
            } else {
                representatives[key] = result.count
                result.append(window)
            }
        }
        return result
    }

    private func mergeSharedMinimizeButtons(_ windows: [PickerWindow], membership: inout [Int?]) {
        // A shared accessibility control identifies the same window chrome even if its tab bar is hidden.
        let controls: [(index: Int, button: AXUIElement)] = windows.indices.compactMap { index in
            guard windows[index].minimized,
                  let button: AXUIElement = attribute(kAXMinimizeButtonAttribute, windows[index].element)
            else { return nil }
            return (index, button)
        }
        var remaining = controls
        while let first = remaining.first {
            let siblings = remaining.filter { CFEqual($0.button, first.button) }.map(\.index)
            remaining.removeAll { CFEqual($0.button, first.button) }
            guard siblings.count > 1 else { continue }
            let existing = Set(siblings.compactMap { membership[$0] })
            guard existing.count <= 1 else { continue }
            for index in siblings {
                membership[index] = existing.first ?? (remembered.count + first.index)
            }
        }
    }

    private func observe(_ window: PickerWindow) -> Group? {
        let children: [AXUIElement] = attribute(kAXChildrenAttribute, window.element) ?? []
        // Some Terminal versions wrap the tab bar in a toolbar or an accessibility group.
        let nested = children.prefix(32).flatMap { child -> [AXUIElement] in
            let role: String? = attribute(kAXRoleAttribute, child)
            guard role == kAXToolbarRole || role == kAXGroupRole else { return [] }
            return attribute(kAXChildrenAttribute, child) ?? []
        }
        guard let group = (children + nested).first(where: {
            let role: String? = attribute(kAXRoleAttribute, $0)
            return role == kAXTabGroupRole
        }) else { return nil }
        let tabs: [AXUIElement] = attribute(kAXTabsAttribute, group) ?? attribute(kAXChildrenAttribute, group) ?? []
        guard tabs.count > 1 else { return nil }
        let titles = tabs.compactMap { tab -> String? in
            let title: String? = attribute(kAXTitleAttribute, tab) ?? attribute(kAXDescriptionAttribute, tab)
            return title?.trimmingCharacters(in: .whitespacesAndNewlines)
        }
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
