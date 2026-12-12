import CouchpadCore
import SwiftUI

/// Last command sent in trackpad mode, so the card can light up the matching part.
@MainActor
final class TrackpadFeedback: ObservableObject {
    @Published private(set) var flashed: RemoteCommand?
    private var clearTask: Task<Void, Never>?

    func flash(_ command: RemoteCommand) {
        flashed = command
        clearTask?.cancel()
        clearTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 220_000_000)
            guard !Task.isCancelled else { return }
            self?.flashed = nil
        }
    }
}

/// The legend shown in trackpad mode. The pointer is frozen, so nothing here is clickable.
struct TrackpadCard: View {
    @ObservedObject var feedback: TrackpadFeedback

    var body: some View {
        VStack(spacing: 0) {
            Label("Trackpad Mode", systemImage: "cursorarrow.rays")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.top, 36)
            Spacer()
            dpad
            Spacer()
            Text("Swipe to navigate").font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
            HStack(spacing: 5) {
                KeyCap(symbol: "arrow.up")
                KeyCap(symbol: "arrow.down")
                KeyCap(symbol: "arrow.left")
                KeyCap(symbol: "arrow.right")
                Text("·").foregroundStyle(.tertiary).padding(.horizontal, 3)
                KeyCap(symbol: "return")
                Text("Select").font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
            }
            .padding(.top, 10)
            HStack(spacing: 8) {
                GestureChip(arrow: "arrow.right", symbol: "arrow.uturn.backward", title: "Back", lit: lit(.back))
                GestureChip(arrow: "arrow.left", symbol: "house", title: "Home", lit: lit(.home))
                GestureChip(arrow: "arrow.up", symbol: "speaker.wave.2", title: "Vol +", lit: lit(.volumeUp))
                GestureChip(arrow: "arrow.down", symbol: "speaker.wave.1", title: "Vol −", lit: lit(.volumeDown))
            }
            .padding(.top, 22)
            HStack(spacing: 6) {
                Text("ESC")
                    .font(.system(size: 10, weight: .bold))
                    .padding(.horizontal, 7).padding(.vertical, 4)
                    .background(RoundedRectangle(cornerRadius: 4).fill(Color.white.opacity(0.1)))
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.white.opacity(0.15)))
                Text("to exit").font(.system(size: 12)).foregroundStyle(.secondary)
            }
            .padding(.top, 22)
            .padding(.bottom, 36)
        }
        .frame(width: 400, height: 545)
        .background(RoundedRectangle(cornerRadius: 36, style: .continuous).fill(Color(white: 0.075)))
        .overlay(RoundedRectangle(cornerRadius: 36, style: .continuous).stroke(Color.white.opacity(0.1)))
        .shadow(color: .black.opacity(0.5), radius: 30, y: 10)
        .environment(\.colorScheme, .dark)
        .animation(.easeOut(duration: 0.12), value: feedback.flashed)
    }

    private func lit(_ command: RemoteCommand) -> Bool { feedback.flashed == command }

    private var dpad: some View {
        ZStack {
            chevron("chevron.up", .up).offset(y: -80)
            chevron("chevron.down", .down).offset(y: 80)
            chevron("chevron.left", .left).offset(x: -82)
            chevron("chevron.right", .right).offset(x: 82)
            VStack(spacing: 2) {
                Image(systemName: "checkmark").font(.system(size: 16, weight: .semibold))
                Text("Select").font(.system(size: 11, weight: .semibold))
            }
            .foregroundStyle(.white)
            .frame(width: 80, height: 80)
            .background(Circle().fill(Color.white.opacity(lit(.select) ? 0.3 : 0.14)))
            .overlay(Circle().stroke(Color.white.opacity(0.22)))
            .scaleEffect(lit(.select) ? 0.94 : 1)
        }
        .frame(height: 200)
    }

    private func chevron(_ symbol: String, _ command: RemoteCommand) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 18, weight: .light))
            .foregroundStyle(Color.white.opacity(lit(command) ? 1 : 0.45))
            .scaleEffect(lit(command) ? 1.25 : 1)
    }
}

private struct KeyCap: View {
    let symbol: String
    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 9, weight: .bold))
            .frame(width: 20, height: 20)
            .background(RoundedRectangle(cornerRadius: 4).fill(Color.white.opacity(0.1)))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.white.opacity(0.15)))
    }
}

/// "2 →  Back": a two-finger swipe and what it does.
private struct GestureChip: View {
    let arrow: String
    let symbol: String
    let title: String
    let lit: Bool

    var body: some View {
        VStack(spacing: 5) {
            HStack(spacing: 4) {
                Text("2")
                    .font(.system(size: 8, weight: .bold))
                    .frame(width: 12, height: 12)
                    .background(Circle().fill(Color.white.opacity(0.18)))
                Image(systemName: arrow).font(.system(size: 8, weight: .semibold)).foregroundStyle(.secondary)
            }
            Label(title, systemImage: symbol)
                .font(.system(size: 11, weight: .semibold))
                .labelStyle(.titleAndIcon)
        }
        .padding(.horizontal, 10)
        .frame(height: 46)
        .background(RoundedRectangle(cornerRadius: 9).fill(Color.white.opacity(lit ? 0.2 : 0.08)))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color.white.opacity(0.14)))
    }
}
