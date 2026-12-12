import CouchpadCore
import SwiftUI

struct AudioView: View {
    @EnvironmentObject private var model: AppModel
    @State private var busyID: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Speakers").font(.headline)
                Spacer()
                if model.outputsLoading { ProgressView().controlSize(.small) }
                IconButton(symbol: "arrow.clockwise", help: "Refresh speakers") {
                    Task { await model.loadOutputs() }
                }
                .disabled(!model.canRouteAudio)
            }
            if model.canRouteAudio {
                outputList
                Text("Click a speaker to add or remove it. Pin keeps it listed. The star marks your favorite for the Toggle Favorite Device shortcut; click it again to clear.")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Spacer()
                Text("Speaker switching needs AirPlay pairing.")
                    .font(.callout).foregroundStyle(.secondary)
                Button("Pair Again") { model.beginPairing() }
                Spacer()
            }
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 10)
        .task {
            if model.canRouteAudio && model.isConnected && model.discovered.isEmpty { await model.loadOutputs() }
        }
    }

    private var outputList: some View {
        ScrollView {
            VStack(spacing: 6) {
                ForEach(model.audioOutputs) { output in
                    OutputRow(output: output, isFavorite: model.settings.favoriteOutputID == output.id,
                              isBusy: busyID == output.id) {
                        busyID = output.id
                        Task {
                            await model.toggleOutput(output)
                            busyID = nil
                        }
                    }
                }
            }
        }
    }
}

private struct OutputRow: View {
    @EnvironmentObject private var model: AppModel
    let output: AudioOutput
    let isFavorite: Bool
    let isBusy: Bool
    let toggle: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button(action: toggle) {
                HStack(spacing: 10) {
                    Image(systemName: output.isTVSpeakers ? "tv" : "hifispeaker.fill")
                        .frame(width: 20)
                    Text(output.name).lineLimit(1)
                    Spacer()
                    if isBusy {
                        ProgressView().controlSize(.small)
                    } else if output.isActive {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.accentColor)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(isBusy)
            if !output.isTVSpeakers {
                IconButton(symbol: output.isPinned ? "pin.fill" : "pin", help: output.isPinned ? "Unpin" : "Pin") {
                    model.togglePin(output)
                }
            }
            IconButton(symbol: isFavorite ? "star.fill" : "star",
                       help: isFavorite ? "Remove favorite" : "Make favorite (Toggle Favorite Device shortcut)") {
                model.toggleFavorite(output)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(output.isActive ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.05))
        )
    }
}
