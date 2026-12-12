import CouchpadCore
import ServiceManagement
import SwiftUI

/// In-popover Settings: the Apple TV, general options and controls.
struct SettingsPanel: View {
    @EnvironmentObject private var model: AppModel
    let openShortcutSettings: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            NavBar(title: "Settings", back: { model.route = .home })
            PanelPage {
                if let device = model.device { DeviceCard(device: device) }
                GeneralGroup()
                ControlGroup(openShortcutSettings: openShortcutSettings)
                HStack {
                    Text("Couchpad \(Self.version)").font(.system(size: 11)).foregroundStyle(.secondary)
                    Spacer()
                    CapsuleButton(title: "Quit Couchpad") { NSApp.terminate(nil) }
                }
                .padding(.top, 16)
            }
        }
    }

    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }
}

private struct DeviceCard: View {
    @EnvironmentObject private var model: AppModel
    let device: SavedDevice
    @State private var confirmRemove = false

    var body: some View {
        GroupCard {
            HStack(spacing: 12) {
                Image(systemName: "appletv.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(.secondary)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(Color.primary.opacity(0.1)))
                VStack(alignment: .leading, spacing: 2) {
                    Text(device.name).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                    HStack(spacing: 5) {
                        Circle().fill(model.isConnected ? Color.green : Color.secondary).frame(width: 6, height: 6)
                        Text(model.connection.label).font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    Text(device.address).font(.system(size: 10)).foregroundStyle(.tertiary)
                }
                Spacer(minLength: 6)
                if model.isConnected {
                    CapsuleButton(title: "Disconnect") { model.disconnect() }
                } else {
                    CapsuleButton(title: "Connect") {
                        model.cancelReconnect()
                        model.connection = .connecting
                        Task { await model.connect() }
                    }
                    .disabled(model.isConnecting)
                }
            }
            .padding(12)
            RowDivider()
            SettingsRow(symbol: "bolt.fill", tint: .orange, title: "Wake-on-LAN",
                        subtitle: device.mac ?? "No MAC address saved") {
                CapsuleButton(title: "Wake") { model.send(.wake) }
            }
            RowDivider()
            SettingsRow(symbol: "magnifyingglass", tint: .blue, title: "Other Apple TVs") {
                CapsuleButton(title: "Scan…") { model.beginPairing() }
            }
            if !device.hasAirPlayPairing {
                RowDivider()
                SettingsRow(symbol: "airplayaudio", tint: .teal, title: "Speaker switching",
                            subtitle: "Needs AirPlay pairing") {
                    CapsuleButton(title: "Pair…") { model.beginPairing() }
                }
            }
            RowDivider()
            removeRow
        }
    }

    /// Confirmed in place: a system dialog would close the popover.
    @ViewBuilder private var removeRow: some View {
        if confirmRemove {
            HStack(spacing: 8) {
                Text("Remove \(device.name) and its pairing keys?")
                    .font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                CapsuleButton(title: "Cancel") { confirmRemove = false }
                CapsuleButton(title: "Remove", destructive: true) {
                    confirmRemove = false
                    model.forgetDevice()
                }
            }
            .padding(12)
        } else {
            HStack {
                Spacer()
                CapsuleButton(title: "Remove Device…") { confirmRemove = true }
            }
            .padding(12)
        }
    }
}

private struct GeneralGroup: View {
    @EnvironmentObject private var model: AppModel
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        GroupHeader("General")
        GroupCard {
            SettingsRow(symbol: "power", tint: .gray, title: "Open at Login") {
                Toggle("", isOn: Binding(get: { launchAtLogin }, set: setLaunchAtLogin))
                    .toggleStyle(.switch).labelsHidden().controlSize(.small)
            }
            RowDivider()
            SettingsRow(symbol: "eye.slash.fill", tint: .teal, title: "Hide Automatically",
                        subtitle: "Close the remote when you click elsewhere") {
                Toggle("", isOn: Binding(get: { model.preferences.hideAutomatically },
                                         set: { value in model.updatePreferences { $0.with(hideAutomatically: value) } }))
                    .toggleStyle(.switch).labelsHidden().controlSize(.small)
            }
            RowDivider()
            Button { model.route = .notifications } label: {
                SettingsRow(symbol: "bell.badge.fill", tint: .red, title: "Notifications") {
                    Text(model.preferences.notifications.isEnabled
                         ? "\(model.preferences.notifications.enabledCount) on" : "Off")
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        if let loginError { GroupFootnote(loginError) }
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            loginError = nil
        } catch {
            loginError = "Couldn't change the login item: \(error.localizedDescription)"
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }
}

private struct ControlGroup: View {
    @EnvironmentObject private var model: AppModel
    let openShortcutSettings: () -> Void

    var body: some View {
        GroupHeader("Control")
        GroupCard {
            SettingsRow(symbol: "arrow.counterclockwise", tint: .pink, title: "Skip Interval") {
                Picker("", selection: Binding(get: { model.preferences.skipSeconds },
                                              set: { value in model.updatePreferences { $0.with(skipSeconds: value) } })) {
                    ForEach(Preferences.skipChoices, id: \.self) { Text("\($0) seconds").tag($0) }
                }
                .labelsHidden()
                .fixedSize()
            }
            RowDivider()
            SettingsRow(symbol: "hand.point.up.left.fill", tint: .blue, title: "Trackpad Speed") {
                Slider(value: Binding(get: { model.settings.trackpadSpeed },
                                      set: { value in model.update { $0.with(trackpadSpeed: value) } }),
                       in: 0.5...3)
                    .controlSize(.small)
                    .frame(width: 120)
            }
            RowDivider()
            SettingsRow(symbol: "app.badge.fill", tint: .blue, title: "App Icons",
                        subtitle: "Look up icons on the App Store") {
                Toggle("", isOn: Binding(get: { model.preferences.fetchAppIcons }, set: { value in
                    model.updatePreferences { $0.with(fetchAppIcons: value) }
                    model.icons.load(model.apps, fetch: value)
                }))
                .toggleStyle(.switch).labelsHidden().controlSize(.small)
            }
            RowDivider()
            SettingsRow(symbol: "keyboard.fill", tint: .purple, title: "Global Shortcuts",
                        subtitle: "Work in any app") {
                Toggle("", isOn: Binding(get: { model.settings.shortcutsEnabled }, set: model.setShortcutsEnabled))
                    .toggleStyle(.switch).labelsHidden().controlSize(.small)
            }
            RowDivider()
            SettingsRow(symbol: "command", tint: .gray, title: "Keyboard Shortcuts") {
                CapsuleButton(title: "Edit…", action: openShortcutSettings)
            }
            RowDivider()
            Button { model.route = .macros } label: {
                SettingsRow(symbol: "bolt.fill", tint: .orange, title: "Macros") {
                    Text("\(model.settings.macros.count)").font(.system(size: 12)).foregroundStyle(.secondary)
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
}

/// Which events post a macOS notification.
struct NotificationsPanel: View {
    @EnvironmentObject private var model: AppModel

    private var prefs: NotificationPreferences { model.preferences.notifications }

    var body: some View {
        VStack(spacing: 0) {
            NavBar(title: "Notifications", back: { model.route = .settings })
            PanelPage {
                GroupCard {
                    SettingsRow(symbol: "bell.badge.fill", tint: .red, title: "Allow Notifications",
                                subtitle: "Show alerts in Notification Center") {
                        Toggle("", isOn: Binding(get: { prefs.isEnabled },
                                                 set: { value in Task { await model.setNotificationsEnabled(value) } }))
                            .toggleStyle(.switch).labelsHidden().controlSize(.small)
                    }
                }
                group("Connection", [.connected, .disconnected, .connectionFailed, .reconnected])
                group("AirPods", [.airPodsSelected, .airPodsRemoved])
                group("Other", [.pairingCompleted])
            }
        }
    }

    @ViewBuilder
    private func group(_ title: String, _ events: [NotificationPreferences.Event]) -> some View {
        GroupHeader(title)
        GroupCard {
            ForEach(Array(events.enumerated()), id: \.element) { index, event in
                if index > 0 { RowDivider() }
                SettingsRow(title: event.title) {
                    Toggle("", isOn: Binding(
                        get: { prefs.events.contains(event) },
                        set: { value in model.updatePreferences { $0.with(notifications: $0.notifications.setting(event, on: value)) } }
                    ))
                    .toggleStyle(.switch).labelsHidden().controlSize(.small)
                }
            }
        }
        .disabled(!prefs.isEnabled)
        .opacity(prefs.isEnabled ? 1 : 0.5)
    }
}
