import AppKit
import ApplicationServices
import SwiftUI

struct PickerWindow {
    let application: NSRunningApplication
    let element: AXUIElement
    let title: String
    let minimized: Bool
    let focused: Bool

    var applicationName: String { application.localizedName ?? "Aplicativo" }
}

/// Only the AX queries run off the main thread. The panel and session are main-actor isolated.
@MainActor
final class WindowPicker {
    var onDiagnostic: ((String) -> Void)?
    private let catalogQueue = DispatchQueue(label: "dev.commandtab.windows", qos: .userInitiated)
    private let terminalTabs = TerminalTabs()
    private var warmingTerminal = false
    private let model = PickerModel()
    private var panel: NSPanel?
    private var anchorFrame: NSRect?
    private var session: UUID?
    private var offset = 0
    private var commitWhenReady = false
    private var focusTask: Task<Void, Never>?
    private var recentlyFocused: [AXUIElement] = []

    var isOpen: Bool { session != nil }

    func advance(by step: Int) {
        if isOpen {
            offset += step
            updateSelection()
            return
        }

        open(initialStep: step)
    }

    func openFromMenu() {
        cancel()
        open(initialStep: 0)
    }

    private func open(initialStep: Int) {
        guard AXIsProcessTrusted() else { return }
        focusTask?.cancel()
        let id = UUID()
        session = id
        offset = initialStep
        model.loading = true
        model.windows = []
        model.selected = 0
        anchorFrame = (NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main)?.visibleFrame
        let storedSize = UserDefaults.standard.object(forKey: PickerIconSize.key) as? Double ?? PickerIconSize.defaultValue
        model.iconSize = CGFloat(min(max(storedSize, PickerIconSize.range.lowerBound), PickerIconSize.range.upperBound))
        model.visibleLimit = PickerLayout.visibleLimit(for: anchorFrame?.width ?? 800, tileSize: model.tileSize)
        model.showsCloseButton = initialStep == 0
        onDiagnostic?("Seletor · Buscando janelas.")
        showPanel()

        let workspace = NSWorkspace.shared
        let frontmost = workspace.frontmostApplication
        let focusedPID = frontmost?.processIdentifier
        let apps = workspace.runningApplications.filter {
            $0.activationPolicy == .regular && $0 != NSRunningApplication.current
        }.sorted {
            if $0 == frontmost { return $1 != frontmost }
            if $1 == frontmost { return false }
            return ($0.localizedName ?? "").localizedStandardCompare($1.localizedName ?? "") == .orderedAscending
        }

        catalogQueue.async { [weak self, terminalTabs] in
            let windows = apps.flatMap {
                WindowRestorer().pickerWindows(for: $0, focusedPID: focusedPID, terminalTabs: terminalTabs)
            }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.session == id else { return }
                self.model.loading = false
                self.model.windows = self.order(windows)
                if let current = windows.first(where: \.focused) { self.recordFocus(current.element) }
                self.updateSelection()
                if self.commitWhenReady {
                    self.confirm()
                } else {
                    self.positionPanel()
                }
            }
        }
    }

    func rememberFrontmostTerminal() {
        guard !warmingTerminal, let app = NSWorkspace.shared.frontmostApplication,
              terminalTabs.isTerminal(app) else { return }
        warmingTerminal = true
        catalogQueue.async { [weak self, terminalTabs] in
            _ = WindowRestorer().pickerWindows(for: app, focusedPID: app.processIdentifier, terminalTabs: terminalTabs)
            DispatchQueue.main.async { [weak self] in self?.warmingTerminal = false }
        }
    }

    private func order(_ windows: [PickerWindow]) -> [PickerWindow] {
        var remaining = windows
        var ordered: [PickerWindow] = []
        if let index = remaining.firstIndex(where: \.focused) {
            ordered.append(remaining.remove(at: index))
        }
        for recent in recentlyFocused {
            if let index = remaining.firstIndex(where: { CFEqual($0.element, recent) }) {
                ordered.append(remaining.remove(at: index))
            }
        }
        return ordered + remaining
    }

    private func recordFocus(_ window: AXUIElement) {
        recentlyFocused.removeAll { CFEqual($0, window) }
        recentlyFocused.insert(window, at: 0)
        if recentlyFocused.count > 30 { recentlyFocused.removeLast() }
    }

    private func updateSelection() {
        let windows = model.windows
        guard !windows.isEmpty else { return }
        let base = windows.firstIndex(where: \.focused) ?? (offset > 0 ? -1 : 0)
        model.selected = ((base + offset) % windows.count + windows.count) % windows.count
    }

    func choose(_ index: Int) {
        guard model.windows.indices.contains(index) else { return }
        model.selected = index
        confirm()
    }

    func confirm() {
        guard isOpen else { return }
        if model.loading {
            commitWhenReady = true
            return
        }
        guard model.windows.indices.contains(model.selected) else {
            onDiagnostic?("Seletor · Nenhuma janela disponível.")
            cancel()
            return
        }
        let window = model.windows[model.selected]
        cancel()
        onDiagnostic?("Seletor · \(window.applicationName): Aguardando confirmação do foco.")
        focusTask = Task { [weak self] in
            let outcome = await WindowRestorer().focus(window)
            guard !Task.isCancelled, let self else { return }
            if case .focused = outcome { self.recordFocus(window.element) }
            self.onDiagnostic?("Seletor · \(window.applicationName): \(outcome.message)")
        }
    }

    func cancel() {
        focusTask?.cancel()
        focusTask = nil
        session = nil
        offset = 0
        commitWhenReady = false
        panel?.orderOut(nil)
        model.windows = []
    }

    private func showPanel() {
        if panel == nil {
            let panel = NSPanel(
                contentRect: NSRect(origin: .zero, size: model.panelSize),
                styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false
            )
            panel.isOpaque = false
            panel.isFloatingPanel = true
            panel.hasShadow = true
            panel.backgroundColor = .clear
            panel.hidesOnDeactivate = false
            panel.isReleasedWhenClosed = false
            panel.level = .floating
            panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
            let hostingView = PickerHostingView(rootView: PickerView(
                model: model, select: { [weak self] in self?.choose($0) },
                move: { [weak self] in self?.advance(by: $0) },
                close: { [weak self] in self?.cancel() }
            ))
            hostingView.sizingOptions = []
            panel.contentView = hostingView
            self.panel = panel
        }

        positionPanel()
        panel?.orderFrontRegardless()
    }

    private func positionPanel() {
        guard let panel else { return }
        let size = model.panelSize
        if let frame = anchorFrame {
            panel.setFrame(NSRect(x: frame.midX - size.width / 2, y: frame.midY - size.height / 2,
                                  width: size.width, height: size.height), display: true)
        } else {
            panel.setContentSize(size)
        }
    }
}

private enum PickerLayout {
    static let spacing: CGFloat = 6
    static let padding: CGFloat = 18
    static let arrowWidth: CGFloat = 22
    static let minimumWidth: CGFloat = 280

    static func visibleLimit(for screenWidth: CGFloat, tileSize: CGFloat) -> Int {
        let reservedWidth = 2 * (padding + arrowWidth) + 32
        let slots = (screenWidth - reservedWidth + spacing) / (tileSize + spacing)
        return max(1, min(9, Int(slots)))
    }
}

@MainActor
private final class PickerModel: ObservableObject {
    @Published var windows: [PickerWindow] = []
    @Published var selected = 0
    @Published var loading = false
    @Published var visibleLimit = 5
    @Published var showsCloseButton = false

    var iconSize = CGFloat(PickerIconSize.defaultValue)
    var tileSize: CGFloat { iconSize + 16 }

    var hasOverflow: Bool { windows.count > visibleLimit }

    var panelSize: NSSize {
        let count = min(windows.count, visibleLimit)
        let iconRow = CGFloat(count) * tileSize
            + CGFloat(max(0, count - 1)) * PickerLayout.spacing
        let arrows = hasOverflow ? 2 * (PickerLayout.arrowWidth + PickerLayout.spacing) : 0
        let width = max(PickerLayout.minimumWidth, iconRow + arrows + 2 * PickerLayout.padding)
        return NSSize(width: width, height: iconSize + 70)
    }
}

private struct PickerView: View {
    @ObservedObject var model: PickerModel
    let select: (Int) -> Void
    let move: (Int) -> Void
    let close: () -> Void

    private var visibleIndices: Range<Int> {
        let count = min(model.visibleLimit, model.windows.count)
        let start = max(0, min(model.selected - count / 2, model.windows.count - count))
        return start..<(start + count)
    }

    var body: some View {
        panelContent
            .padding(.horizontal, PickerLayout.padding)
            .frame(width: model.panelSize.width, height: model.panelSize.height)
            .modifier(PickerSurface())
            .overlay(alignment: .topTrailing) {
                if model.showsCloseButton {
                    Button(action: close) {
                        Image(systemName: "xmark").font(.caption.weight(.semibold))
                            .frame(width: 22, height: 22)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Fechar seletor")
                    .padding(6)
                }
            }
            .accessibilityLabel("Alternar janela")
    }

    @ViewBuilder
    private var panelContent: some View {
        if model.loading {
            ProgressView("Buscando janelas…")
        } else if model.windows.isEmpty {
            Text("Nenhuma janela disponível.")
                .foregroundStyle(.secondary)
        } else {
            VStack(spacing: 8) {
                HStack(spacing: PickerLayout.spacing) {
                    if model.hasOverflow {
                        navigationButton("chevron.left", label: "Janela anterior", step: -1)
                    }

                    ForEach(visibleIndices, id: \.self) { index in
                        tile(model.windows[index], at: index)
                    }

                    if model.hasOverflow {
                        navigationButton("chevron.right", label: "Próxima janela", step: 1)
                    }
                }

                if model.windows.indices.contains(model.selected) {
                    let selected = model.windows[model.selected]
                    HStack(spacing: 5) {
                        if selected.minimized {
                            Image(systemName: "minus.circle")
                                .foregroundStyle(.secondary)
                                .accessibilityLabel("Minimizada")
                        }
                        Text(selected.title)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    .font(.system(size: 13, weight: .medium))
                    .frame(height: 16)
                }
            }
        }
    }

    private func navigationButton(_ symbol: String, label: String, step: Int) -> some View {
        Button { move(step) } label: {
            Image(systemName: symbol)
                .frame(width: PickerLayout.arrowWidth, height: 36)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func tile(_ window: PickerWindow, at index: Int) -> some View {
        let selected = index == model.selected
        return Button { select(index) } label: {
            Group {
                if let icon = window.application.icon {
                    Image(nsImage: icon).resizable().scaledToFit()
                } else {
                    Image(systemName: "macwindow").font(.system(size: 43, weight: .light))
                }
            }
            .frame(width: model.iconSize, height: model.iconSize)
            .frame(width: model.tileSize, height: model.tileSize)
            .contentShape(Rectangle())
            .background(selected ? Color.primary.opacity(0.10) : .clear,
                        in: RoundedRectangle(cornerRadius: 17))
            .overlay(RoundedRectangle(cornerRadius: 17).strokeBorder(
                selected ? Color.primary.opacity(0.28) : .clear, lineWidth: 1.5
            ))
            .overlay(alignment: .topTrailing) {
                if window.minimized {
                    Image(systemName: "minus.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(6)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(window.applicationName), \(window.title)\(window.minimized ? ", minimizada" : "")")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .id(index)
    }
}

private struct PickerSurface: ViewModifier {
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 25)
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            content.glassEffect(.regular, in: shape)
        } else {
            content.background(.regularMaterial, in: shape)
                .overlay(shape.strokeBorder(.quaternary).allowsHitTesting(false))
        }
        #else
        content.background(.regularMaterial, in: shape)
            .overlay(shape.strokeBorder(.quaternary).allowsHitTesting(false))
        #endif
    }
}

private final class PickerHostingView: NSHostingView<PickerView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
