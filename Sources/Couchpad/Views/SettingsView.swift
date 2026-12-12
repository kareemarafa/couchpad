import CouchpadCore
import SwiftUI

/// Window for editing keyboard shortcuts; everything else lives in the popover.
struct SettingsView: View {
    var body: some View {
        ShortcutSettings().frame(width: 460, height: 560)
    }
}

private struct ShortcutSettings: View {
    @EnvironmentObject private var model: AppModel
    @State private var error: String?

    var body: some View {
        Form {
            Section {
                Toggle("Use global keyboard shortcuts", isOn: Binding(
                    get: { model.settings.shortcutsEnabled },
                    set: model.setShortcutsEnabled
                ))
                Text("Shortcuts work in any app. Click a shortcut to change it; press ⌫ while recording to clear it.")
                    .font(.caption).foregroundStyle(.secondary)
                if let error {
                    Text(error).font(.caption).foregroundStyle(.red)
                }
            }
            ForEach(ShortcutMap.sections, id: \.title) { section in
                Section(section.title) {
                    ForEach(section.actions, id: \.key) { action in
                        row(action)
                    }
                }
                .disabled(!model.settings.shortcutsEnabled)
            }
            Section {
                Button("Restore Defaults") {
                    let defaultCombos = Set(ShortcutMap.defaults.bindings.values)
                    let macroBindings = model.settings.shortcuts.bindings.filter {
                        guard case .macro = $0.key else { return false }
                        return !defaultCombos.contains($0.value)
                    }
                    let restored = ShortcutMap(bindings: ShortcutMap.defaults.bindings.merging(macroBindings) { d, _ in d })
                    model.update { $0.with(shortcuts: restored) }
                    error = nil
                }
            }
        }
        .formStyle(.grouped)
    }

    private func row(_ action: ShortcutAction) -> some View {
        HStack {
            Text(action.title)
            Spacer()
            ShortcutRecorder(combo: model.settings.shortcuts.combo(for: action)) { combo in
                assign(combo, to: action)
            }
        }
    }

    private func assign(_ combo: KeyCombo?, to action: ShortcutAction) {
        do {
            let updated = try combo.map { try model.settings.shortcuts.binding($0, to: action) }
                ?? model.settings.shortcuts.removing(action)
            model.update { $0.with(shortcuts: updated) }
            error = nil
        } catch ShortcutConflictError.alreadyUsed(let owner) {
            error = "\(combo?.displayString ?? "") is already used by \(owner.title)."
        } catch {
            self.error = error.localizedDescription
        }
    }
}
