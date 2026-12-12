import AppKit
import CouchpadCore
import Foundation
import os

enum ConnectionState: Equatable {
    case noDevice
    case connecting
    case connected
    case reconnecting(attempt: Int)
    case failed(String)
    /// The user chose Disconnect; nothing reconnects until they choose Connect.
    case disconnected

    var label: String {
        switch self {
        case .disconnected: return "Disconnected"
        case .noDevice: return "Not paired"
        case .connecting: return "Connecting…"
        case .connected: return "Connected"
        case .reconnecting: return "Reconnecting…"
        case .failed: return "Offline"
        }
    }
}

/// App-wide state and the single place that talks to the helper.
@MainActor
final class AppModel: ObservableObject {
    static let log = Logger(subsystem: "app.couchpad", category: "model")

    @Published private(set) var settings: AppSettings
    @Published var connection: ConnectionState = .noDevice
    @Published var pairing: PairingState?
    @Published var banner: Banner?
    @Published var setupProblem: String?
    @Published var apps: [TVApp] = []
    @Published var appsLoading = false
    @Published var discovered: [DiscoveredDevice] = []
    @Published var activeOutputIDs: Set<String> = []
    @Published var outputsLoading = false
    @Published var runningMacroID: UUID?
    @Published var isMuted = false
    @Published private(set) var preferences: Preferences
    /// Which screen the popover shows.
    @Published var route: PanelRoute = .home

    let keychain = KeychainStore()
    private let store: SettingsStore
    private let defaults: UserDefaults
    let notifier = Notifier()
    let icons = AppIconStore()
    private(set) var bridge: BridgeClient?
    private var reconnectTask: Task<Void, Never>?
    private var bannerTask: Task<Void, Never>?
    private let reconnectPolicy = ReconnectPolicy()
    private var reconnectAttempt = 0
    private(set) var isConnecting = false
    /// Bumped by each pairing start and cancel; see AppModel+Pairing.
    var pairingAttempt = 0
    /// Whether this pairing attempt's AirPlay step succeeded.
    var pairedAirPlay = false
    private var lostWhileConnecting = false
    private var observingWake = false
    private var helperStartedAt = Date()
    private var helperRestarts = 0
    private static let maxHelperRestarts = 5

    /// Hooks the app delegate fills in.
    var onShortcutsChanged: (() -> Void)?
    var onTrackpadRequested: (() -> Void)?
    var onPreferencesChanged: (() -> Void)?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        preferences = Preferences.load(from: defaults)
        store = SettingsStore(store: defaults)
        let result = store.load()
        settings = result.settings
        if case .recovered(_, let reason) = result {
            Self.log.error("settings reset: \(reason, privacy: .public)")
            banner = Banner(text: "Saved settings couldn't be read and were reset.", isError: true)
        }
        connection = settings.device == nil ? .noDevice : .connecting
    }

    var device: SavedDevice? { settings.device }
    var isConnected: Bool { connection == .connected }

    // MARK: - Settings

    func update(_ transform: (AppSettings) -> AppSettings) {
        let updated = transform(settings)
        guard updated != settings else { return }
        let shortcutsChanged = updated.shortcuts != settings.shortcuts
            || updated.shortcutsEnabled != settings.shortcutsEnabled
        settings = updated
        do {
            try store.save(updated)
        } catch {
            Self.log.error("save failed: \(error.localizedDescription, privacy: .public)")
            show("Couldn't save settings: \(error.localizedDescription)", isError: true)
        }
        if shortcutsChanged { onShortcutsChanged?() }
    }

    func updatePreferences(_ transform: (Preferences) -> Preferences) {
        let updated = transform(preferences)
        guard updated != preferences else { return }
        preferences = updated
        do {
            try updated.save(to: defaults)
        } catch {
            Self.log.error("preferences save failed: \(error.localizedDescription, privacy: .public)")
            show("Couldn't save settings: \(error.localizedDescription)", isError: true)
        }
        onPreferencesChanged?()
    }

    /// Turns notifications on (asking macOS first) or off.
    func setNotificationsEnabled(_ enabled: Bool) async {
        if enabled, !(await notifier.requestPermission()) {
            return show("macOS didn't allow notifications. Turn them on in System Settings › Notifications › Couchpad.",
                        isError: true)
        }
        updatePreferences { $0.with(notifications: $0.notifications.with(isEnabled: enabled)) }
    }

    func notify(_ event: NotificationPreferences.Event, _ title: String, _ body: String) {
        notifier.post(event, title: title, body: body, preferences: preferences.notifications)
    }

    // MARK: - Helper lifecycle

    func start() {
        guard let python = HelperLocator.python(), let script = HelperLocator.script() else {
            setupProblem = "Couchpad's Apple TV helper isn't installed. Run scripts/setup-runtime.sh, then reopen Couchpad."
            return
        }
        let bridge = BridgeClient(pythonURL: python, scriptURL: script)
        bridge.onEvent = { [weak self] name, data in self?.handleEvent(name, data) }
        bridge.onExit = { [weak self] status in self?.helperExited(status: status) }
        do {
            try bridge.start()
            self.bridge = bridge
            helperStartedAt = Date()
            setupProblem = nil
            if settings.device != nil && connection != .disconnected { Task { await connect() } }
        } catch {
            setupProblem = "Couldn't start the Apple TV helper: \(error.localizedDescription)"
        }
        observeWakeOnce()
    }

    private func observeWakeOnce() {
        guard !observingWake else { return }
        observingWake = true
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.scheduleReconnect(immediately: true) }
        }
    }

    func shutdown() {
        reconnectTask?.cancel()
        bridge?.stop()
    }

    private func helperExited(status: Int32) {
        bridge = nil
        isMuted = false
        // A helper that ran a while crashed once; one that dies right away is broken.
        if Date().timeIntervalSince(helperStartedAt) > 60 { helperRestarts = 0 }
        helperRestarts += 1
        guard helperRestarts <= Self.maxHelperRestarts else {
            Self.log.fault("helper keeps exiting (\(status)); giving up")
            setupProblem = "Couchpad's Apple TV helper keeps stopping (exit \(status)). "
                + "Run scripts/setup-runtime.sh again, then reopen Couchpad."
            return
        }
        let delay = reconnectPolicy.delay(forAttempt: helperRestarts - 1)
        Self.log.error("helper exited (\(status)); restart \(self.helperRestarts) in \(delay)s")
        // A user's Disconnect survives a helper restart.
        if connection != .disconnected {
            connection = settings.device == nil ? .noDevice : .reconnecting(attempt: 0)
        }
        Task {
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            start()
        }
    }

    private func handleEvent(_ name: String, _ data: JSONValue) {
        switch name {
        case "connection_lost":
            Self.log.notice("connection lost: \(data["reason"]?.stringValue ?? "", privacy: .public)")
            isMuted = false
            guard connection != .disconnected else { return }
            notify(.disconnected, "Disconnected", "\(device?.name ?? "Apple TV") dropped the connection. Reconnecting…")
            if isConnecting {
                lostWhileConnecting = true
            } else {
                scheduleReconnect(immediately: false)
            }
        case "ready":
            break
        default:
            Self.log.debug("unhandled event \(name, privacy: .public)")
        }
    }

    // MARK: - Connection

    /// Closes the connection and stops reconnecting until the user connects again.
    func disconnect() {
        cancelReconnect()
        connection = .disconnected
        isMuted = false
        Task { _ = try? await bridge?.request("disconnect") }
    }

    func connect() async {
        guard let device = settings.device, let bridge, !isConnecting else { return }
        isConnecting = true
        lostWhileConnecting = false
        let retry = await attemptConnect(device: device, bridge: bridge)
        isConnecting = false
        if retry || lostWhileConnecting {
            lostWhileConnecting = false
            scheduleReconnect(immediately: false)
        }
    }

    /// One connection attempt. Returns true when it should be retried later.
    private func attemptConnect(device: SavedDevice, bridge: BridgeClient) async -> Bool {
        let wasReconnecting: Bool
        if case .reconnecting = connection { wasReconnecting = true } else { wasReconnecting = false }
        switch connection {
        case .connected, .reconnecting: break
        default: connection = .connecting
        }
        do {
            let credentials = try storedCredentials(for: device)
            guard !credentials.isEmpty else {
                connection = .failed("Pairing is missing. Pair again.")
                return false
            }
            try await bridge.request("connect", [
                "id": .string(device.id), "address": .string(device.address),
                "credentials": .object(credentials)
            ], timeout: 30)
            // Disconnected or forgotten while this was in flight: that choice wins.
            guard isStillWanted(device) else {
                _ = try? await bridge.request("disconnect")
                return false
            }
            connection = .connected
            reconnectAttempt = 0
            isMuted = false
            if wasReconnecting {
                notify(.reconnected, "Reconnected", "Back in control of \(device.name).")
            } else {
                notify(.connected, "Connected", "Couchpad is connected to \(device.name).")
            }
            await refreshAfterConnect()
            return false
        } catch where !isStillWanted(device) {
            return false
        } catch let error as BridgeError where error.code == "auth" {
            connection = .failed(error.localizedDescription)
            notify(.connectionFailed, "Connection failed", error.localizedDescription)
            return false
        } catch {
            Self.log.error("connect failed: \(error.localizedDescription, privacy: .public)")
            // Only the first failure in a row notifies; retries stay quiet.
            if !wasReconnecting {
                notify(.connectionFailed, "Connection failed", "Couldn't reach \(device.name). Retrying…")
            }
            return true
        }
    }

    /// False once the user chose Disconnect or the device was forgotten or replaced.
    private func isStillWanted(_ device: SavedDevice) -> Bool {
        connection != .disconnected && settings.device?.id == device.id
    }

    /// Waits for an in-flight connect to finish (used before connecting to a new pairing).
    func waitForConnectToFinish() async {
        while isConnecting {
            try? await Task.sleep(nanoseconds: 200_000_000)
        }
    }

    private func storedCredentials(for device: SavedDevice) throws -> [String: JSONValue] {
        var credentials: [String: JSONValue] = [:]
        if let companion = try keychain.load(deviceID: device.id, protocol: .companion) {
            credentials["companion"] = .string(companion)
        }
        // A leftover AirPlay key from an earlier pairing would fail authentication.
        if device.hasAirPlayPairing, let airplay = try keychain.load(deviceID: device.id, protocol: .airplay) {
            credentials["airplay"] = .string(airplay)
        }
        return credentials
    }

    private func refreshAfterConnect() async {
        await loadApps()
        await loadOutputs()
    }

    func scheduleReconnect(immediately: Bool) {
        guard settings.device != nil, bridge != nil, connection != .disconnected else { return }
        // A rejected or missing pairing won't fix itself; keep "pair again" on screen.
        if case .failed = connection { return }
        reconnectTask?.cancel()
        let delay = immediately ? 0 : reconnectPolicy.delay(forAttempt: reconnectAttempt)
        reconnectAttempt += 1
        connection = .reconnecting(attempt: reconnectAttempt)
        reconnectTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard !Task.isCancelled else { return }
            await self?.connect()
        }
    }

    func cancelReconnect() {
        reconnectTask?.cancel()
        reconnectTask = nil
        reconnectAttempt = 0
    }

    // MARK: - Sending

    /// Sends a remote button, reporting failures in the banner.
    func send(_ command: RemoteCommand) {
        Task { await perform(command) }
    }

    func perform(_ command: RemoteCommand) async {
        guard let bridge else { return show("The Apple TV helper isn't running.", isError: true) }
        do {
            if command == .wake {
                try await bridge.request("wake", ["mac": settings.device?.mac.map(JSONValue.string) ?? .null])
                if !isConnected && connection != .disconnected { await connect() }
            } else {
                let args = Self.commandArgs(command, skipSeconds: preferences.skipSeconds)
                let result = try await bridge.request("command", args, timeout: 12)
                if let muted = result["muted"]?.boolValue {
                    if command == .mute { show(muted ? "Muted" : "Unmuted") }
                    isMuted = muted
                }
            }
        } catch {
            report(error, doing: command.title)
        }
    }

    /// Arguments for the helper's "command": skips carry the chosen interval.
    nonisolated static func commandArgs(_ command: RemoteCommand, skipSeconds: Int) -> [String: JSONValue] {
        var args: [String: JSONValue] = ["name": .string(command.rawValue)]
        if command == .skipForward || command == .skipBackward {
            args["seconds"] = .number(Double(skipSeconds))
        }
        return args
    }

    /// The shortcut for an action as "⌥H", or nil when shortcuts are off or unset.
    func shortcutHint(for action: ShortcutAction) -> String? {
        guard settings.shortcutsEnabled else { return nil }
        return settings.shortcuts.combo(for: action)?.displayString
    }

    func setShortcutsEnabled(_ enabled: Bool) {
        update { $0.with(shortcutsEnabled: enabled) }
    }

    func perform(_ action: ShortcutAction) {
        switch action {
        case .command(let command): send(command)
        case .trackpadMode: onTrackpadRequested?()
        case .toggleFavoriteOutput: Task { await toggleFavoriteOutput() }
        case .macro(let id):
            if let macro = settings.macros.first(where: { $0.id == id }) { run(macro) }
        }
    }

    // MARK: - Banner

    func report(_ error: Error, doing action: String) {
        if let bridgeError = error as? BridgeError, bridgeError.code == "not_connected",
           connection == .disconnected {
            return show("\(action): disconnected. Choose Connect in Settings.", isError: true)
        }
        if let bridgeError = error as? BridgeError, bridgeError.code == "not_connected" {
            scheduleReconnect(immediately: true)
            return show("\(action): not connected. Reconnecting…", isError: true)
        }
        show("\(action): \(error.localizedDescription)", isError: true)
    }

    func show(_ text: String, isError: Bool = false) {
        banner = Banner(text: text, isError: isError)
        bannerTask?.cancel()
        bannerTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard !Task.isCancelled else { return }
            self?.banner = nil
        }
    }
}

struct Banner: Equatable {
    let text: String
    let isError: Bool
}
