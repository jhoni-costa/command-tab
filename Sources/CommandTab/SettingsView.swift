import Carbon.HIToolbox
import SwiftUI

enum SwitchingShortcut: String, CaseIterable, Identifiable {
    case commandPicker, optionPicker, system, activation, controlOptionTab, controlOptionSpace

    var id: Self { self }

    var label: String {
        switch self {
        case .commandPicker: "⌘Tab · Seletor de janelas"
        case .optionPicker: "⌥Tab · Seletor de janelas"
        case .system: "⌘Tab · Seletor do macOS com restauração"
        case .activation: "Ao ativar um aplicativo"
        case .controlOptionTab: "⌃⌥Tab · Aplicativo anterior"
        case .controlOptionSpace: "⌃⌥Espaço · Aplicativo anterior"
        }
    }

    var pickerModifier: PickerShortcutMonitor.Modifier? {
        switch self {
        case .commandPicker: .command
        case .optionPicker: .option
        default: nil
        }
    }

    var keyCode: UInt32? {
        switch self {
        case .commandPicker, .optionPicker, .system, .activation: nil
        case .controlOptionTab: UInt32(kVK_Tab)
        case .controlOptionSpace: UInt32(kVK_Space)
        }
    }
}

enum PickerIconSize {
    static let key = "pickerIconSize"
    static let range = 64.0...128.0
    static let defaultValue = 108.0
}

@MainActor
final class SettingsState: ObservableObject {
    @Published var accessibility = false
    @Published var monitorStatus = "Verificando…"
    @Published var lastAttempt = "Nenhuma tentativa nesta sessão."
    @Published var shortcut = SwitchingShortcut.commandPicker
    @Published var checkingRestoration = false
    @Published var reopening = false
}

struct SettingsView: View {
    @AppStorage(PickerIconSize.key) private var iconSize = PickerIconSize.defaultValue
    @ObservedObject var state: SettingsState
    let openAccessibility: () -> Void
    let requestAccessibility: () -> Void
    let reopenApplication: () -> Void
    let updateShortcut: (SwitchingShortcut) -> Void
    let refresh: () -> Void
    let testRestoration: () -> Void
    let revealApplication: () -> Void

    private var deviceAccessLabel: String {
        if #available(macOS 27.0, *) { return "Controle do Dispositivo e Acesso a Dados" }
        return "Acessibilidade"
    }

    var body: some View {
        Form {
            Section("Permissões") {
                LabeledContent(deviceAccessLabel) {
                    Label(state.accessibility ? "Concedida" : "Pendente",
                          systemImage: state.accessibility ? "checkmark.circle.fill" : "exclamationmark.circle")
                        .foregroundStyle(state.accessibility ? Color.green : Color.orange)
                }
                if !state.accessibility {
                    Text("Ative o Command Tab nos Ajustes do Sistema. Se a chave já estiver ligada, reabra o app. Se continuar pendente, substitua a entrada pelo pacote atual usando − e +.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    HStack {
                        Button("Solicitar Acessibilidade…", action: requestAccessibility)
                        Button("Abrir Ajustes do Sistema…", action: openAccessibility)
                        Button("Mostrar app no Finder", action: revealApplication)
                    }
                }
            }

            Section("Restauração") {
                Picker("Modo de alternância", selection: Binding(
                    get: { state.shortcut }, set: updateShortcut
                )) {
                    ForEach(SwitchingShortcut.allCases) { shortcut in
                        Text(shortcut.label).tag(shortcut)
                    }
                }
                Text("No seletor de janelas, mantenha ⌘ ou ⌥ pressionado e use Tab para navegar. Solte a tecla para confirmar ou pressione Esc para cancelar.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("Aparência") {
                LabeledContent("Tamanho dos ícones") {
                    HStack {
                        Slider(value: $iconSize, in: PickerIconSize.range, step: 4) {
                            Text("Tamanho dos ícones")
                        }
                        .frame(width: 160)
                        Text("\(Int(iconSize)) pt").monospacedDigit()
                    }
                }
            }

            Section("Diagnóstico") {
                LabeledContent("Monitor", value: state.monitorStatus)
                Text(state.lastAttempt)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                HStack {
                    Button("Verificar acesso", action: refresh)
                    Button("Reabrir Command Tab", action: reopenApplication)
                        .disabled(state.reopening)
                    Button("Testar no app anterior", action: testRestoration)
                        .disabled(!state.accessibility || state.checkingRestoration)
                }
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 660, minHeight: 600)
    }

}
