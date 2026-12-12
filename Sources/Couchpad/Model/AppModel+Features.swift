import CouchpadCore
import Foundation

// Apps, keyboard text, audio outputs and macros.
extension AppModel {
    // MARK: Apps

    func loadApps() async {
        guard let bridge else { return }
        appsLoading = true
        defer { appsLoading = false }
        do {
            let result = try await bridge.request("apps", timeout: 20)
            apps = (result.arrayValue ?? []).compactMap(TVApp.init(json:))
            icons.load(apps, fetch: preferences.fetchAppIcons)
        } catch {
            report(error, doing: "Loading apps")
        }
    }

    func launch(_ app: TVApp) {
        Task {
            do {
                try await bridge?.request("launch", ["bundle_id": .string(app.id)])
            } catch {
                report(error, doing: "Opening \(app.name)")
            }
        }
    }

    // MARK: Keyboard

    func setText(_ text: String) async {
        do {
            try await bridge?.request("text_set", ["text": .string(String(text.prefix(1000)))])
        } catch let error as BridgeError where error.code == "unsupported" || error.code == "blocked" {
            show("Select a text field on the TV first.", isError: true)
        } catch {
            report(error, doing: "Typing")
        }
    }

    // MARK: Audio outputs

    var audioOutputs: [AudioOutput] {
        guard let device = settings.device else { return [] }
        return AudioOutput.list(tv: device, discovered: discovered, activeIDs: activeOutputIDs,
                                pinned: settings.pinnedOutputs)
    }

    var canRouteAudio: Bool { settings.device?.hasAirPlayPairing == true }

    func loadOutputs() async {
        guard let bridge, canRouteAudio else { return }
        outputsLoading = true
        defer { outputsLoading = false }
        do {
            async let scanned = bridge.request("scan", ["timeout": 4], timeout: 15)
            async let current = bridge.request("outputs")
            let (scanResult, currentResult) = try await (scanned, current)
            discovered = (scanResult.arrayValue ?? []).compactMap(DiscoveredDevice.init(json:))
            activeOutputIDs = Set((currentResult.arrayValue ?? []).compactMap { $0["id"]?.stringValue })
        } catch {
            report(error, doing: "Loading speakers")
        }
    }

    /// Adds or removes a speaker. Returns false (after showing why) when it failed.
    @discardableResult
    func toggleOutput(_ output: AudioOutput) async -> Bool {
        guard let bridge else { return false }
        let args: [String: JSONValue] = output.isActive
            ? ["add": [], "remove": [.string(output.id)]]
            : ["add": [.string(output.id)], "remove": []]
        do {
            let result = try await bridge.request("set_outputs", args, timeout: 20)
            activeOutputIDs = Set((result.arrayValue ?? []).compactMap { $0["id"]?.stringValue })
            if output.name.localizedCaseInsensitiveContains("AirPods") {
                if activeOutputIDs.contains(output.id) {
                    notify(.airPodsSelected, "\(output.name) connected", "The Apple TV's sound now plays on \(output.name).")
                } else {
                    notify(.airPodsRemoved, "\(output.name) removed", "\(output.name) is no longer an audio output.")
                }
            }
            return true
        } catch {
            report(error, doing: output.isActive ? "Disconnecting \(output.name)" : "Connecting \(output.name)")
            return false
        }
    }

    func togglePin(_ output: AudioOutput) {
        update { $0.togglingPinnedOutput(id: output.id, name: output.name) }
    }

    func toggleFavorite(_ output: AudioOutput) {
        update { $0.togglingFavoriteOutput(id: output.id, name: output.name) }
    }

    func toggleFavoriteOutput() async {
        guard let favoriteID = settings.favoriteOutputID else {
            return show("Star a favorite speaker in the speaker list first.", isError: true)
        }
        if activeOutputIDs.isEmpty { await loadOutputs() }
        guard let output = audioOutputs.first(where: { $0.id == favoriteID }) else {
            return show("Your favorite speaker isn't available.", isError: true)
        }
        guard await toggleOutput(output) else { return }  // the error is already showing
        show(activeOutputIDs.contains(favoriteID) ? "\(output.name) connected" : "\(output.name) disconnected")
    }

    // MARK: Macros

    func run(_ macro: Macro) {
        guard let bridge else { return }
        guard runningMacroID == nil else { return show("Another macro is still running.", isError: true) }
        runningMacroID = macro.id
        let driver = BridgeMacroDriver(bridge: bridge, mac: settings.device?.mac, skipSeconds: preferences.skipSeconds)
        Task {
            defer { runningMacroID = nil }
            do {
                switch try await MacroRunner(driver: driver).run(macro) {
                case .completed: break
                case .skippedConditionNotMet:
                    show("“\(macro.name)” didn't run: its conditions aren't met right now.")
                }
            } catch {
                report(error, doing: macro.name)
            }
        }
    }

    func save(_ macro: Macro, shortcut: KeyCombo?) throws {
        try macro.validate()
        let shortcuts = try shortcut.map { try settings.shortcuts.binding($0, to: .macro(macro.id)) }
            ?? settings.shortcuts.removing(.macro(macro.id))
        update { $0.upserting(macro).with(shortcuts: shortcuts) }
    }

    func deleteMacro(_ macro: Macro) {
        update { $0.removingMacro(id: macro.id) }
    }
}

/// Adapts the helper bridge to the macro runner's driver protocol.
struct BridgeMacroDriver: MacroDriver {
    let bridge: BridgeClient
    let mac: String?
    let skipSeconds: Int

    func send(_ command: RemoteCommand) async throws {
        if command == .wake {
            try await bridge.request("wake", ["mac": mac.map(JSONValue.string) ?? .null])
        } else {
            try await bridge.request("command", AppModel.commandArgs(command, skipSeconds: skipSeconds), timeout: 8)
        }
    }

    func launchApp(bundleID: String) async throws {
        try await bridge.request("launch", ["bundle_id": .string(bundleID)])
    }

    func setText(_ text: String) async throws {
        try await bridge.request("text_set", ["text": .string(text)])
    }

    func currentAppBundleID() async throws -> String? {
        try await bridge.request("current_app")["id"]?.stringValue
    }
}
