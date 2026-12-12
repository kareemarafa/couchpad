import Foundation

/// A device found on the network by a scan.
public struct DiscoveredDevice: Codable, Hashable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let address: String
    public let model: String
    public let mac: String?
    public let isAppleTV: Bool
    /// AirPlay device id, used when routing audio to this device.
    public let airplayID: String?

    public init(id: String, name: String, address: String, model: String, mac: String?,
                isAppleTV: Bool, airplayID: String?) {
        self.id = id
        self.name = name
        self.address = address
        self.model = model
        self.mac = mac
        self.isAppleTV = isAppleTV
        self.airplayID = airplayID
    }

    public init?(json: JSONValue) {
        guard let id = json["id"]?.stringValue, let name = json["name"]?.stringValue else { return nil }
        self.init(
            id: id,
            name: name,
            address: json["address"]?.stringValue ?? "",
            model: json["model"]?.stringValue ?? "",
            mac: json["mac"]?.stringValue,
            isAppleTV: json["is_apple_tv"]?.boolValue ?? false,
            airplayID: json["airplay_id"]?.stringValue
        )
    }
}

/// The paired Apple TV remembered between launches (credentials live in the Keychain).
public struct SavedDevice: Codable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let address: String
    public let mac: String?
    public let airplayID: String?
    public let hasAirPlayPairing: Bool

    public init(id: String, name: String, address: String, mac: String?,
                airplayID: String?, hasAirPlayPairing: Bool) {
        self.id = id
        self.name = name
        self.address = address
        self.mac = mac
        self.airplayID = airplayID
        self.hasAirPlayPairing = hasAirPlayPairing
    }

    public init(device: DiscoveredDevice, hasAirPlayPairing: Bool) {
        self.init(id: device.id, name: device.name, address: device.address, mac: device.mac,
                  airplayID: device.airplayID, hasAirPlayPairing: hasAirPlayPairing)
    }
}

public struct TVApp: Codable, Hashable, Identifiable, Sendable {
    public let id: String
    public let name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }

    public init?(json: JSONValue) {
        guard let id = json["id"]?.stringValue else { return nil }
        self.init(id: id, name: json["name"]?.stringValue ?? id)
    }

    /// Case- and diacritic-insensitive match on name or bundle id.
    public static func filter(_ apps: [TVApp], query: String) -> [TVApp] {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        let sorted = apps.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        guard !trimmed.isEmpty else { return sorted }
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        return sorted.filter {
            $0.name.range(of: trimmed, options: options) != nil
                || $0.id.range(of: trimmed, options: options) != nil
        }
    }
}

/// An AirPlay speaker the Apple TV can send its audio to.
public struct AudioOutput: Hashable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let isActive: Bool
    public let isPinned: Bool
    public let isTVSpeakers: Bool

    public init(id: String, name: String, isActive: Bool, isPinned: Bool, isTVSpeakers: Bool) {
        self.id = id
        self.name = name
        self.isActive = isActive
        self.isPinned = isPinned
        self.isTVSpeakers = isTVSpeakers
    }

    /// Builds the output list: TV speakers first, then pinned, then the rest by name.
    /// Pinned devices stay listed even when they weren't found on this scan.
    public static func list(
        tv: SavedDevice,
        discovered: [DiscoveredDevice],
        activeIDs: Set<String>,
        pinned: [String: String]
    ) -> [AudioOutput] {
        let tvID = tv.airplayID ?? tv.id
        let tvSpeakers = AudioOutput(
            id: tvID, name: "TV Speakers",
            isActive: activeIDs.isEmpty || activeIDs.contains(tvID),
            isPinned: pinned[tvID] != nil, isTVSpeakers: true
        )
        let speakers = discovered
            .filter { !$0.isAppleTV && $0.airplayID != nil && $0.airplayID != tvID }
            .map { ($0.airplayID ?? $0.id, $0.name) }
        let found = Dictionary(speakers) { first, _ in first }
        let missingPinned = pinned.filter { found[$0.key] == nil && $0.key != tvID }
        let others = found.merging(missingPinned) { current, _ in current }
            .map { id, name in
                AudioOutput(id: id, name: name, isActive: activeIDs.contains(id),
                            isPinned: pinned[id] != nil, isTVSpeakers: false)
            }
            .sorted {
                if $0.isPinned != $1.isPinned { return $0.isPinned }
                return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
        return [tvSpeakers] + others
    }
}
