import AppKit
import Carbon.HIToolbox
import CouchpadCore
import SwiftUI

/// Click, then press a key combination. Esc cancels; ⌫ clears.
struct ShortcutRecorder: View {
    @EnvironmentObject private var model: AppModel
    let combo: KeyCombo?
    let onChange: (KeyCombo?) -> Void

    @State private var recording = false
    @State private var monitor: Any?

    var body: some View {
        Button(action: toggle) {
            Text(label)
                .font(.system(.body, design: .rounded))
                .foregroundStyle(recording ? Color.accentColor : (combo == nil ? .secondary : .primary))
                .frame(minWidth: 96)
        }
        .help(recording ? "Press keys · Esc to cancel · ⌫ to clear" : "Click to record a shortcut")
        .onDisappear(perform: stop)
    }

    private var label: String {
        if recording { return "Press keys…" }
        return combo?.displayString ?? "None"
    }

    private func toggle() {
        recording ? stop() : start()
    }

    private func start() {
        // Registered hot keys would swallow the combo before we see it.
        HotKeyCenter.shared.unregisterAll()
        recording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            handle(event)
            return nil
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if recording {
            recording = false
            model.onShortcutsChanged?()
        }
    }

    private func handle(_ event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let keyCode = UInt32(event.keyCode)
        if keyCode == KeyCombo.Key.escape && flags.isEmpty {
            return stop()
        }
        if keyCode == KeyCombo.Key.delete && flags.isEmpty {
            onChange(nil)
            return stop()
        }
        let combo = KeyCombo(keyCode: keyCode, modifiers: Self.carbonModifiers(flags))
        guard combo.hasRequiredModifier else {
            NSSound.beep()
            return
        }
        onChange(combo)
        stop()
    }

    static func carbonModifiers(_ flags: NSEvent.ModifierFlags) -> UInt32 {
        var result: UInt32 = 0
        if flags.contains(.command) { result |= KeyCombo.Modifier.command }
        if flags.contains(.option) { result |= KeyCombo.Modifier.option }
        if flags.contains(.control) { result |= KeyCombo.Modifier.control }
        if flags.contains(.shift) { result |= KeyCombo.Modifier.shift }
        return result
    }
}
