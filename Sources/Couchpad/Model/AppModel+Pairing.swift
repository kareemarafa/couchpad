import CouchpadCore
import Foundation

/// Steps of pairing: pick a TV, confirm, then AirPlay (speakers and volume)
/// and Companion (remote control). AirPlay is optional; Companion isn't.
enum PairingState: Equatable {
    case scanning
    case choose([DiscoveredDevice])
    /// Device picked; nothing asked of the TV yet.
    case ready(DiscoveredDevice)
    case starting(DiscoveredDevice, PairingProtocol)
    case enterCode(DiscoveredDevice, PairingProtocol)
    case verifying(DiscoveredDevice, PairingProtocol)
    /// The TV rejected the code. Its code is now spent; the user asks for a new one.
    case codeRejected(DiscoveredDevice, PairingProtocol, String)
    case failed(String)

    var device: DiscoveredDevice? {
        switch self {
        case .ready(let device), .starting(let device, _), .enterCode(let device, _), .verifying(let device, _),
             .codeRejected(let device, _, _):
            return device
        case .scanning, .choose, .failed:
            return nil
        }
    }

    /// The protocol being paired, for the step indicator.
    var step: PairingProtocol? {
        switch self {
        case .starting(_, let proto), .enterCode(_, let proto), .verifying(_, let proto),
             .codeRejected(_, let proto, _):
            return proto
        case .ready:
            return .airplay
        case .scanning, .choose, .failed:
            return nil
        }
    }

    var isBusy: Bool {
        switch self {
        case .scanning, .starting, .verifying: return true
        default: return false
        }
    }
}

extension AppModel {
    /// Starts a new pairing attempt. Every async step checks it still belongs to the
    /// current attempt, so a reply arriving after Cancel can't revive the flow.
    func beginPairing() {
        pairingAttempt += 1
        let attempt = pairingAttempt
        pairing = .scanning
        Task { await scanForAppleTVs(attempt) }
    }

    private func isCurrent(_ attempt: Int) -> Bool { attempt == pairingAttempt }

    private func scanForAppleTVs(_ attempt: Int) async {
        guard let bridge else { return pairing = .failed("The Apple TV helper isn't running.") }
        do {
            let result = try await bridge.request("scan", ["timeout": 5], timeout: 20)
            guard isCurrent(attempt) else { return }
            let devices = (result.arrayValue ?? []).compactMap(DiscoveredDevice.init(json:))
            discovered = devices
            pairing = .choose(devices.filter(\.isAppleTV))
        } catch {
            guard isCurrent(attempt) else { return }
            pairing = .failed("Scanning failed: \(error.localizedDescription)")
        }
    }

    func choose(_ device: DiscoveredDevice) {
        pairingAttempt += 1
        pairing = .ready(device)
    }

    /// "Start Pairing": AirPlay first, then Companion.
    func startPairing() {
        guard case .ready(let device) = pairing else { return }
        pairedAirPlay = false
        let attempt = pairingAttempt
        Task { await startStep(device, protocol: .airplay, attempt: attempt) }
    }

    private func startStep(_ device: DiscoveredDevice, protocol proto: PairingProtocol, attempt: Int) async {
        guard let bridge, isCurrent(attempt) else { return }
        pairing = .starting(device, proto)
        do {
            try await bridge.request("pair_begin", [
                "id": .string(device.id), "protocol": .string(proto.rawValue), "address": .string(device.address)
            ], timeout: 30)
            guard isCurrent(attempt) else { return }
            pairing = .enterCode(device, proto)
        } catch {
            guard isCurrent(attempt) else { return }
            if proto == .airplay {
                // Remote control works without AirPlay; only speaker switching needs it.
                AppModel.log.notice("AirPlay pairing unavailable: \(error.localizedDescription, privacy: .public)")
                show("AirPlay pairing isn't available, so speaker switching will be off.", isError: true)
                await startStep(device, protocol: .companion, attempt: attempt)
            } else {
                discardUnfinishedKeys(for: device)
                pairing = .failed("Couldn't start pairing: \(error.localizedDescription)")
            }
        }
    }

    func submitCode(_ code: String) {
        guard case .enterCode(let device, let proto) = pairing else { return }
        let digits = code.filter(\.isNumber)
        guard digits.count == 4 else { return show("Enter the 4-digit code shown on the TV.", isError: true) }
        // Switch state now so a second submit (typing + Return) can't send the code twice.
        pairing = .verifying(device, proto)
        let attempt = pairingAttempt
        Task { await verify(code: digits, device: device, protocol: proto, attempt: attempt) }
    }

    private func verify(code: String, device: DiscoveredDevice, protocol proto: PairingProtocol, attempt: Int) async {
        guard let bridge else { return }
        let credentials: String
        do {
            let result = try await bridge.request("pair_finish", ["pin": .string(code)], timeout: 30)
            guard let value = result["credentials"]?.stringValue, !value.isEmpty else {
                throw BridgeError.malformed("no credentials returned")
            }
            credentials = value
        } catch {
            AppModel.log.error("pairing \(proto.rawValue, privacy: .public) failed: \(error.localizedDescription, privacy: .public)")
            guard isCurrent(attempt) else { return }
            return pairing = .codeRejected(device, proto, error.localizedDescription)
        }
        guard isCurrent(attempt) else { return }  // cancelled while the TV was answering
        do {
            try keychain.save(credentials, deviceID: device.id, protocol: proto)
        } catch {
            discardUnfinishedKeys(for: device)
            return pairing = .failed("Paired, but the keys couldn't be saved: \(error.localizedDescription)")
        }
        if proto == .airplay {
            pairedAirPlay = true
            await startStep(device, protocol: .companion, attempt: attempt)
        } else {
            await finishPairing(device, hasAirPlay: pairedAirPlay)
        }
    }

    /// After a rejected code: ask the TV to show a fresh one.
    func requestNewCode() {
        guard case .codeRejected(let device, let proto, _) = pairing else { return }
        let attempt = pairingAttempt
        Task { await startStep(device, protocol: proto, attempt: attempt) }
    }

    /// Skips AirPlay pairing and goes on to Companion; speaker switching stays off.
    func skipAirPlayPairing() {
        let device: DiscoveredDevice
        switch pairing {
        case .enterCode(let current, .airplay), .codeRejected(let current, .airplay, _): device = current
        default: return
        }
        pairingAttempt += 1  // drop any AirPlay reply still on its way
        let attempt = pairingAttempt
        pairedAirPlay = false
        Task {
            _ = try? await bridge?.request("pair_cancel")
            await startStep(device, protocol: .companion, attempt: attempt)
        }
    }

    func cancelPairing() {
        pairingAttempt += 1
        if let device = pairing?.device { discardUnfinishedKeys(for: device) }
        pairing = nil
        Task { _ = try? await bridge?.request("pair_cancel") }
    }

    /// Keys saved for a device whose pairing never finished would be orphaned.
    /// The paired TV keeps its keys (re-pairing it only replaced them).
    private func discardUnfinishedKeys(for device: DiscoveredDevice) {
        guard device.id != settings.device?.id else { return }
        keychain.delete(deviceID: device.id)
    }

    private func finishPairing(_ device: DiscoveredDevice, hasAirPlay: Bool) async {
        if let previous = settings.device, previous.id != device.id {
            keychain.delete(deviceID: previous.id)
        }
        if !hasAirPlay {
            keychain.delete(deviceID: device.id, protocol: .airplay)
        }
        update { $0.with(device: .some(SavedDevice(device: device, hasAirPlayPairing: hasAirPlay))) }
        pairing = nil
        route = .home
        cancelReconnect()
        await waitForConnectToFinish()
        connection = .connecting
        await connect()
        notify(.pairingCompleted, "Paired", "Couchpad is paired with \(device.name).")
        if isConnected { show("Paired with \(device.name).") }
    }

    /// Forgets the Apple TV and its credentials.
    func forgetDevice() {
        guard let device = settings.device else { return }
        cancelReconnect()
        Task { try? await bridge?.request("disconnect") }
        keychain.delete(deviceID: device.id)
        update { $0.with(device: .some(nil), favoriteOutputID: .some(nil)) }
        apps = []
        activeOutputIDs = []
        connection = .noDevice
    }
}
