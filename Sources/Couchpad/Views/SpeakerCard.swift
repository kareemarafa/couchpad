import CouchpadCore
import SwiftUI

/// Footer card showing where the TV's sound is going. The chevron opens the
/// speaker list; the pin keeps the current speaker listed.
struct SpeakerCard: View {
    @EnvironmentObject private var model: AppModel
    @Binding var isExpanded: Bool

    private var active: [AudioOutput] { model.audioOutputs.filter(\.isActive) }
    private var primary: AudioOutput? { active.first }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(Circle().fill(Color.accentColor))
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                Text(subtitle).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            if let primary, !primary.isTVSpeakers, active.count == 1 {
                Button { model.togglePin(primary) } label: {
                    Image(systemName: primary.isPinned ? "pin.fill" : "pin")
                        .foregroundStyle(primary.isPinned ? Color.accentColor : Color.secondary)
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle())
                .help(primary.isPinned ? "Unpin" : "Pin")
            }
            Image(systemName: "chevron.down")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.secondary)
                .rotationEffect(.degrees(isExpanded ? 180 : 0))
                .frame(width: 24, height: 28)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .liquidGlass(in: RoundedRectangle(cornerRadius: 22, style: .continuous), interactive: false) {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(GlassTint.fill)
                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(GlassTint.highlight))
                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(GlassTint.stroke, lineWidth: 1))
        }
        .contentShape(Rectangle())
        .onTapGesture { withAnimation(.easeOut(duration: 0.15)) { isExpanded.toggle() } }
        .help(isExpanded ? "Hide speakers" : "Choose speakers")
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .task {
            if model.canRouteAudio && model.isConnected && model.discovered.isEmpty { await model.loadOutputs() }
        }
    }

    private var title: String {
        guard model.canRouteAudio, !active.isEmpty else { return "TV Speakers" }
        return active.map(\.name).joined(separator: ", ")
    }

    private var subtitle: String {
        guard model.canRouteAudio else { return "Pair AirPlay to switch speakers" }
        if active.count > 1 { return "\(active.count) speakers" }
        return primary?.isTVSpeakers == false ? "AirPlay" : model.device?.name ?? "Apple TV"
    }

    private var symbol: String {
        guard let primary, model.canRouteAudio else { return "tv" }
        if active.count > 1 { return "hifispeaker.2.fill" }
        if primary.isTVSpeakers { return "tv" }
        let name = primary.name.lowercased()
        if name.contains("airpods max") { return "airpodsmax" }
        if name.contains("airpods") { return "airpodspro" }
        if name.contains("homepod") { return "homepod.fill" }
        return "hifispeaker.fill"
    }
}
