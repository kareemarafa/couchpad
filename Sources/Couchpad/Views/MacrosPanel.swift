import CouchpadCore
import SwiftUI

/// Tint for a macro's icon tile, picked from its symbol.
func macroTint(_ symbol: String) -> Color {
    switch symbol {
    case "popcorn.fill", "bolt.fill", "sun.max.fill": return .orange
    case "forward.fill", "play.fill", "tv.fill": return .blue
    case "moon.zzz.fill": return .indigo
    case "music.note", "star.fill": return .pink
    case "gamecontroller.fill": return .green
    default: return .purple
    }
}

struct MacrosPanel: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            NavBar(title: "Macros", back: { model.route = .settings }) {
                GlassButton(symbol: "plus", size: 30, help: "New macro") {
                    model.route = .editMacro(Macro(name: "", steps: []))
                }
            }
            PanelPage {
                if model.settings.macros.isEmpty {
                    Text("Macros run several remote actions in a row, like waking the TV and opening an app. Add one with +.")
                        .font(.system(size: 12)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        .padding(.top, 40)
                } else {
                    GroupCard {
                        ForEach(Array(model.settings.macros.enumerated()), id: \.element.id) { index, macro in
                            if index > 0 { RowDivider(inset: 58) }
                            MacroRow(macro: macro)
                        }
                    }
                    .padding(.top, 8)
                    GroupFootnote("Click a macro to edit it; right-click to run, edit or delete it.")
                }
            }
        }
    }
}

private struct MacroRow: View {
    @EnvironmentObject private var model: AppModel
    let macro: Macro

    var body: some View {
        HStack(spacing: 12) {
            IconTile(symbol: macro.displaySymbol, tint: macroTint(macro.displaySymbol), size: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(macro.name).font(.system(size: 14, weight: .medium)).lineLimit(1)
                Text(subtitle).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 6)
            Button { model.run(macro) } label: {
                Image(systemName: model.runningMacroID == macro.id ? "hourglass" : "play.fill")
                    .font(.system(size: 10, weight: .bold))
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(Color.primary.opacity(0.12)))
                    .overlay(Circle().stroke(Color.primary.opacity(0.15)))
            }
            .buttonStyle(PressableStyle())
            .disabled(model.runningMacroID != nil)
            .help("Run \(macro.name)")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .onTapGesture { model.route = .editMacro(macro) }
        .contextMenu {
            Button("Run") { model.run(macro) }
            Button("Edit") { model.route = .editMacro(macro) }
            Divider()
            Button("Delete", role: .destructive) { model.deleteMacro(macro) }
        }
    }

    private var subtitle: String {
        var parts: [String] = []
        if let combo = model.settings.shortcuts.combo(for: .macro(macro.id)) { parts.append(combo.displayString) }
        parts.append("\(macro.steps.count) step\(macro.steps.count == 1 ? "" : "s")")
        if !macro.conditions.isEmpty {
            parts.append("\(macro.conditions.count) condition\(macro.conditions.count == 1 ? "" : "s")")
        }
        return parts.joined(separator: " · ")
    }
}

struct MacroEditorPanel: View {
    @EnvironmentObject private var model: AppModel
    let original: Macro

    @State private var name: String
    @State private var symbol: String
    @State private var steps: [MacroStep]
    @State private var conditions: [MacroCondition]
    @State private var shortcut: KeyCombo?
    @State private var loadedShortcut = false
    @State private var error: String?

    init(original: Macro) {
        self.original = original
        _name = State(initialValue: original.name)
        _symbol = State(initialValue: original.displaySymbol)
        _steps = State(initialValue: original.steps)
        _conditions = State(initialValue: original.conditions)
    }

    private var isNew: Bool { !model.settings.macros.contains { $0.id == original.id } }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Text(isNew ? "New Macro" : "Edit Macro").font(.system(size: 14, weight: .semibold))
                HStack {
                    CapsuleButton(title: "Cancel") { model.route = .macros }
                        .keyboardShortcut(.cancelAction)
                    Spacer()
                    CapsuleButton(title: "Save", prominent: true, action: save)
                        .keyboardShortcut(.defaultAction)
                }
            }
            .frame(height: 40)
            .padding(.horizontal, 14)
            .padding(.bottom, 8)
            PanelPage {
                nameCard
                shortcutCard.padding(.top, 10)
                GroupHeader("Run Only When")
                ConditionsCard(conditions: $conditions)
                GroupFootnote("All conditions must be met for the macro to run.")
                GroupHeader("Steps")
                StepsCard(steps: $steps)
                if let error {
                    Text(error).font(.system(size: 12)).foregroundStyle(.red)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
                }
                if !isNew {
                    Button("Delete Macro", role: .destructive) {
                        model.deleteMacro(original)
                        model.route = .macros
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.red)
                    .font(.system(size: 12))
                    .padding(.top, 16)
                }
            }
        }
        .onAppear {
            guard !loadedShortcut else { return }
            shortcut = model.settings.shortcuts.combo(for: .macro(original.id))
            loadedShortcut = true
        }
    }

    private var nameCard: some View {
        GroupCard {
            HStack(spacing: 12) {
                Menu {
                    ForEach(Macro.symbolChoices, id: \.self) { choice in
                        Button { symbol = choice } label: { Label(choice, systemImage: choice) }
                    }
                } label: {
                    IconTile(symbol: symbol, tint: macroTint(symbol), size: 38)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Choose an icon")
                TextField("Macro name", text: $name)
                    .textFieldStyle(.plain)
                    .font(.system(size: 16, weight: .medium))
            }
            .padding(12)
        }
    }

    private var shortcutCard: some View {
        GroupCard {
            SettingsRow(symbol: "command", tint: .gray, title: "Keyboard Shortcut") {
                if shortcut != nil {
                    Button { shortcut = nil } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Remove shortcut")
                }
                ShortcutRecorder(combo: shortcut) { shortcut = $0 }
            }
        }
    }

    private func save() {
        let macro = original.with(name: name.trimmingCharacters(in: .whitespaces), conditions: conditions,
                                  steps: steps, symbol: .some(symbol))
        do {
            try model.save(macro, shortcut: shortcut)
            model.route = .macros
        } catch {
            self.error = Self.message(for: error)
        }
    }

    private static func message(for error: Error) -> String {
        switch error {
        case Macro.ValidationError.emptyName: return "Give the macro a name."
        case Macro.ValidationError.noSteps: return "Add at least one step."
        case Macro.ValidationError.invalidWait(let index):
            return "Step \(index + 1): wait must be between 0.5 and \(Int(MacroStep.maxWaitSeconds)) seconds."
        case Macro.ValidationError.emptyText(let index): return "Step \(index + 1): enter some text to type."
        case ShortcutConflictError.alreadyUsed(let action): return "That shortcut is already used by \(action.title)."
        case ShortcutConflictError.missingModifier: return "Shortcuts need ⌘, ⌥ or ⌃."
        default: return error.localizedDescription
        }
    }
}

private struct ConditionsCard: View {
    @EnvironmentObject private var model: AppModel
    @Binding var conditions: [MacroCondition]

    var body: some View {
        GroupCard {
            ForEach(Array(conditions.enumerated()), id: \.offset) { index, condition in
                HStack(spacing: 10) {
                    Image(systemName: condition.isNegated ? "xmark.circle" : "checkmark.circle")
                        .foregroundStyle(.secondary)
                    Text(condition.summary).font(.system(size: 13)).lineLimit(1)
                    Spacer()
                    RemoveButton(help: "Remove condition") {
                        conditions = conditions.enumerated().filter { $0.offset != index }.map(\.element)
                    }
                }
                .padding(.horizontal, 12)
                .frame(height: 40)
                RowDivider()
            }
            Menu {
                Menu("Current app is") { appButtons { .currentAppIs(bundleID: $0.id, name: $0.name) } }
                Menu("Current app is not") { appButtons { .currentAppIsNot(bundleID: $0.id, name: $0.name) } }
            } label: {
                Label("Add Condition…", systemImage: "plus")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .foregroundStyle(Color.accentColor)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
        }
    }

    @ViewBuilder
    private func appButtons(_ make: @escaping (TVApp) -> MacroCondition) -> some View {
        if model.apps.isEmpty {
            Text("Connect to load apps")
        }
        ForEach(TVApp.filter(model.apps, query: "")) { app in
            Button(app.name) { conditions = conditions + [make(app)] }
        }
    }
}

private struct StepsCard: View {
    @EnvironmentObject private var model: AppModel
    @Binding var steps: [MacroStep]

    var body: some View {
        GroupCard {
            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                StepRow(
                    index: index, step: step, count: steps.count,
                    update: { steps = StepList.replacing(steps, at: index, with: $0) },
                    move: { steps = StepList.moving(steps, from: index, by: $0) },
                    remove: { steps = StepList.removing(steps, at: index) }
                )
                RowDivider()
            }
            Menu {
                Menu("Remote Button") {
                    ForEach(RemoteCommand.allCases) { command in
                        Button(command.title) { steps = steps + [.button(command)] }
                    }
                }
                Menu("Open App") {
                    if model.apps.isEmpty { Text("Connect to load apps") }
                    ForEach(TVApp.filter(model.apps, query: "")) { app in
                        Button(app.name) { steps = steps + [.launchApp(bundleID: app.id, name: app.name)] }
                    }
                }
                Button("Type Text") { steps = steps + [.typeText("text")] }
                Button("Wait") { steps = steps + [.wait(seconds: 1)] }
            } label: {
                Label("Add Step…", systemImage: "plus")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .foregroundStyle(Color.accentColor)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
        }
    }
}

private struct StepRow: View {
    let index: Int
    let step: MacroStep
    let count: Int
    let update: (MacroStep) -> Void
    let move: (Int) -> Void
    let remove: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Text("\(index + 1)").font(.system(size: 11).monospacedDigit()).foregroundStyle(.secondary).frame(width: 14)
            IconTile(symbol: step.symbol, tint: tint, size: 24)
            detail
            Spacer(minLength: 4)
            HStack(spacing: 0) {
                arrow("chevron.up", help: "Move up", disabled: index == 0) { move(-1) }
                Divider().frame(height: 14)
                arrow("chevron.down", help: "Move down", disabled: index == count - 1) { move(1) }
            }
            .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.1)))
            RemoveButton(help: "Remove step", action: remove)
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 40)
    }

    private func arrow(_ symbol: String, help: String, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 10, weight: .semibold))
                .frame(width: 24, height: 20).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.35 : 1)
        .help(help)
    }

    private var tint: Color {
        switch step {
        case .launchApp: return .blue
        case .typeText: return .green
        case .wait: return .gray
        case .button(let command):
            switch command {
            case .volumeUp, .volumeDown, .mute: return .orange
            case .wake, .sleep: return .gray
            case .playPause, .next, .previous, .skipForward, .skipBackward: return .pink
            default: return .indigo
            }
        }
    }

    @ViewBuilder private var detail: some View {
        switch step {
        case .typeText(let text):
            TextField("Text", text: Binding(get: { text }, set: { update(.typeText($0)) }))
                .textFieldStyle(.roundedBorder)
        case .wait(let seconds):
            Stepper(value: Binding(get: { seconds }, set: { update(.wait(seconds: $0)) }),
                    in: 0.5...MacroStep.maxWaitSeconds, step: 0.5) {
                Text(step.summary).font(.system(size: 13))
            }
        default:
            Text(step.summary).font(.system(size: 13)).lineLimit(1)
        }
    }
}
