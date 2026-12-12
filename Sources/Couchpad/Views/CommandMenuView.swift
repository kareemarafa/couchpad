import CouchpadCore
import SwiftUI

/// The Menu tab: every remote command by group, with its shortcut. Click a row to send it.
struct CommandMenuView: View {
    @EnvironmentObject private var model: AppModel

    static let groups: [(title: String, commands: [RemoteCommand])] = [
        ("Navigation", [.up, .down, .left, .right, .select, .back, .home, .controlCenter, .appSwitcher]),
        ("Playback", [.playPause, .next, .previous, .skipBackward, .skipForward]),
        ("Volume", [.volumeUp, .volumeDown, .mute]),
        ("Power & More", [.wake, .sleep, .screensaver, .tvSettings, .channelUp, .channelDown])
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Self.groups, id: \.title) { group in
                    Text(group.title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.top, 10)
                        .padding(.bottom, 5)
                    VStack(spacing: 0) {
                        ForEach(group.commands) { command in
                            CommandRow(command: command)
                        }
                    }
                    .padding(.vertical, 4)
                    .liquidGlass(in: RoundedRectangle(cornerRadius: 16, style: .continuous), interactive: false) {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(GlassTint.fill)
                            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(GlassTint.stroke))
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 14)
        }
    }
}

private struct CommandRow: View {
    @EnvironmentObject private var model: AppModel
    let command: RemoteCommand
    @State private var hovering = false

    var body: some View {
        Button { model.send(command) } label: {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
                    .frame(width: 22)
                Text(title).font(.system(size: 14))
                Spacer()
                if let hint = model.shortcutHint(for: .command(command)) {
                    Text(hint).font(.system(size: 13)).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 30)
            .background(RoundedRectangle(cornerRadius: 8).fill(hovering ? Color.primary.opacity(0.08) : .clear)
                .padding(.horizontal, 4))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }

    private var title: String {
        switch command {
        case .back: return "Back / Menu"
        case .playPause: return "Play / Pause"
        default: return command.title
        }
    }

    private var symbol: String {
        switch command {
        case .up: return "chevron.up"
        case .down: return "chevron.down"
        case .left: return "chevron.left"
        case .right: return "chevron.right"
        case .select: return "checkmark.circle"
        case .back: return "chevron.backward"
        case .home: return "house"
        default: return command.symbol
        }
    }
}
