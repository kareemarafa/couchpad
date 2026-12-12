import CouchpadCore
import SwiftUI

/// The Remote tab: clickpad flanked by 30-second skips, a row of navigation
/// buttons, transport and volume pills, then power and system buttons.
struct RemoteView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(spacing: 22) {
            HStack(spacing: 0) {
                glass(.skipBackward, symbol: "gobackward.\(model.preferences.skipSeconds)")
                Spacer(minLength: 0)
                ClickpadView(diameter: 184) { model.send($0) }
                Spacer(minLength: 0)
                glass(.skipForward, symbol: "goforward.\(model.preferences.skipSeconds)")
            }
            row([
                (.back, "chevron.backward", "Back"),
                (.home, "house", "Home"),
                (.controlCenter, "square.grid.3x3", "Control"),
                (.appSwitcher, "square.on.square", "Switcher")
            ])
            HStack(spacing: 12) {
                GlassPill(items: [
                    item(.previous, symbol: "backward.end.fill"),
                    item(.playPause, symbol: "playpause.fill"),
                    item(.next, symbol: "forward.end.fill")
                ])
                GlassPill(items: [
                    item(.volumeDown, symbol: "speaker.wave.1.fill"),
                    muteItem,
                    item(.volumeUp, symbol: "speaker.wave.3.fill")
                ])
            }
            row([
                (.wake, "power", "Wake"),
                (.sleep, "moon.fill", "Sleep"),
                (.screensaver, "photo.stack", "Screen"),
                (.tvSettings, "gearshape", "Settings")
            ])
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
    }

    private func glass(_ command: RemoteCommand, symbol: String) -> some View {
        GlassButton(symbol: symbol, help: hint(command)) { model.send(command) }
    }

    private func row(_ buttons: [(RemoteCommand, String, String)]) -> some View {
        HStack(spacing: 0) {
            ForEach(buttons, id: \.0) { command, symbol, caption in
                GlassButton(symbol: symbol, caption: caption, help: hint(command)) { model.send(command) }
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private func item(_ command: RemoteCommand, symbol: String) -> GlassPill.Item {
        GlassPill.Item(id: command.rawValue, symbol: symbol, help: hint(command)) { model.send(command) }
    }

    /// Mute turns orange while muted and offers to unmute.
    private var muteItem: GlassPill.Item {
        GlassPill.Item(id: "mute", symbol: "speaker.slash.fill",
                       help: model.isMuted ? "Unmute" + shortcut(.mute) : hint(.mute),
                       tint: model.isMuted ? .orange : .primary) { model.send(.mute) }
    }

    private func hint(_ command: RemoteCommand) -> String {
        command.title + shortcut(command)
    }

    /// " (⌥H)" when global shortcuts are on and the command has one.
    private func shortcut(_ command: RemoteCommand) -> String {
        model.shortcutHint(for: .command(command)).map { " (\($0))" } ?? ""
    }
}
