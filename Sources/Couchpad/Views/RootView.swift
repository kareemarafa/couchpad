import CouchpadCore
import SwiftUI

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    let openShortcutSettings: () -> Void
    let startTrackpad: () -> Void

    @State private var tab: PanelTab = .remote
    @State private var showSpeakers = false

    var body: some View {
        VStack(spacing: 0) {
            if let problem = model.setupProblem {
                SetupProblemView(message: problem)
            } else {
                HeaderView(startTrackpad: startTrackpad)
                ConnectionStrip()
                screen.frame(maxHeight: .infinity, alignment: .top)
            }
            if let banner = model.banner {
                BannerView(banner: banner)
            }
        }
        .frame(width: 340, height: 640)
        .animation(.easeOut(duration: 0.15), value: model.banner)
    }

    @ViewBuilder private var screen: some View {
        switch model.pairing {
        case .scanning, .choose, .failed:
            AppleTVsView()
        case .some:
            PairingStepsView()
        case .none where model.device == nil:
            WelcomeView()
        case .none:
            routed
        }
    }

    @ViewBuilder private var routed: some View {
        switch model.route {
        case .home: home
        case .keyboard: KeyboardPanel(close: { model.route = .home })
        case .settings: SettingsPanel(openShortcutSettings: openShortcutSettings)
        case .notifications: NotificationsPanel()
        case .macros: MacrosPanel()
        case .editMacro(let macro): MacroEditorPanel(original: macro).id(macro.id)
        }
    }

    private var home: some View {
        VStack(spacing: 0) {
            TabBar(selection: Binding(get: { tab }, set: { tab = $0; showSpeakers = false }))
                .padding(.horizontal, 14)
                .padding(.bottom, 4)
            Group {
                if showSpeakers {
                    AudioView().padding(.top, 10)
                } else {
                    switch tab {
                    case .remote: RemoteView()
                    case .menu: CommandMenuView().padding(.top, 8)
                    case .apps: AppsView(icons: model.icons).padding(.top, 8)
                    }
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)
            if tab == .remote {
                SpeakerCard(isExpanded: $showSpeakers)
                    .padding([.horizontal, .bottom], 12)
            }
        }
    }
}

/// Three-way glass segmented control.
private struct TabBar: View {
    @Binding var selection: PanelTab

    var body: some View {
        HStack(spacing: 2) {
            ForEach(PanelTab.allCases) { tab in
                Button { selection = tab } label: {
                    Text(tab.rawValue)
                        .font(.system(size: 13, weight: selection == tab ? .semibold : .regular))
                        .frame(maxWidth: .infinity, minHeight: 28)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(selection == tab ? Color.primary.opacity(0.16) : Color.clear)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selection == tab ? .isSelected : [])
            }
        }
        .padding(3)
        .liquidGlass(in: RoundedRectangle(cornerRadius: 11, style: .continuous), interactive: false) {
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(GlassTint.fill)
                .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(GlassTint.stroke, lineWidth: 1))
        }
    }
}

private struct HeaderView: View {
    @EnvironmentObject private var model: AppModel
    let startTrackpad: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "tv")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 36, height: 36)
                .background(Circle().fill(Color.accentColor))
            VStack(alignment: .leading, spacing: 1) {
                Text(model.device?.name ?? "Couchpad").font(.system(size: 15, weight: .semibold)).lineLimit(1)
                HStack(spacing: 5) {
                    Circle().fill(statusColor).frame(width: 7, height: 7)
                    Text(model.connection.label).font(.system(size: 12)).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if model.device != nil && model.pairing == nil {
                GlassButton(symbol: "cursorarrow", size: 30,
                            help: "Trackpad mode" + (model.shortcutHint(for: .trackpadMode).map { " (\($0))" } ?? ""),
                            action: startTrackpad)
                GlassButton(symbol: "keyboard", size: 30, tint: model.route == .keyboard ? .accentColor : .primary,
                            help: "Type on the TV") {
                    model.route = model.route == .keyboard ? .home : .keyboard
                }
                GlassButton(symbol: "gearshape", size: 30, tint: model.route.isSettings ? .white : .primary,
                            fill: model.route.isSettings ? .accentColor : nil, help: "Settings") {
                    model.route = model.route.isSettings ? .home : .settings
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 14)
        .padding(.bottom, 12)
    }

    private var statusColor: Color {
        switch model.connection {
        case .connected: return .green
        case .connecting, .reconnecting: return .orange
        case .disconnected: return .gray
        case .noDevice, .failed: return .red
        }
    }
}

private struct ConnectionStrip: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        if case .failed(let reason) = model.connection {
            HStack {
                Text(reason).font(.caption).lineLimit(2)
                Spacer()
                Button("Retry") { Task { await model.connect() } }.controlSize(.small)
                Button("Pair Again") { model.beginPairing() }.controlSize(.small)
            }
            .padding(8)
            .background(Color.red.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
            .padding(.horizontal, 14)
            .padding(.bottom, 8)
        }
    }
}

struct IconButton: View {
    let symbol: String
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .medium))
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .help(help)
        .accessibilityLabel(help)
    }
}

private struct BannerView: View {
    let banner: Banner

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: banner.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .foregroundStyle(banner.isError ? .orange : .green)
            Text(banner.text).font(.caption).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
        .padding([.horizontal, .bottom], 10)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

private struct SetupProblemView: View {
    let message: String

    var body: some View {
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: "wrench.and.screwdriver").font(.system(size: 36)).foregroundStyle(.secondary)
            Text("Setup needed").font(.title3.bold())
            Text(message).multilineTextAlignment(.center).foregroundStyle(.secondary)
            Button("Quit") { NSApp.terminate(nil) }
            Spacer()
        }
        .padding(24)
    }
}
