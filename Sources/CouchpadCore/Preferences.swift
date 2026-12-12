import Foundation

/// Which events post a macOS notification.
public struct NotificationPreferences: Codable, Equatable, Sendable {
    public enum Event: String, CaseIterable, Codable, Sendable {
        case connected, disconnected, connectionFailed, reconnected
        case airPodsSelected, airPodsRemoved, pairingCompleted

        public var title: String {
            switch self {
            case .connected: return "Connected"
            case .disconnected: return "Disconnected unexpectedly"
            case .connectionFailed: return "Connection failed"
            case .reconnected: return "Reconnected"
            case .airPodsSelected: return "Set as audio output"
            case .airPodsRemoved: return "Removed as audio output"
            case .pairingCompleted: return "Pairing completed"
            }
        }
    }

    public static let defaultEvents: Set<Event> = [.airPodsSelected, .airPodsRemoved, .pairingCompleted]

    /// Master switch; off until the user turns it on (that's when macOS asks for permission).
    public let isEnabled: Bool
    public let events: Set<Event>

    public init(isEnabled: Bool = false, events: Set<Event> = Self.defaultEvents) {
        self.isEnabled = isEnabled
        self.events = events
    }

    public func shouldPost(_ event: Event) -> Bool { isEnabled && events.contains(event) }

    public var enabledCount: Int { isEnabled ? events.count : 0 }

    public func with(isEnabled: Bool? = nil) -> NotificationPreferences {
        NotificationPreferences(isEnabled: isEnabled ?? self.isEnabled, events: events)
    }

    public func setting(_ event: Event, on: Bool) -> NotificationPreferences {
        NotificationPreferences(isEnabled: isEnabled, events: on ? events.union([event]) : events.subtracting([event]))
    }

    private enum CodingKeys: String, CodingKey { case isEnabled, events }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        // Unknown event names (from a newer version) are dropped, not fatal.
        let names = try container.decodeIfPresent([String].self, forKey: .events)
        self.init(
            isEnabled: try container.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? false,
            events: names.map { Set($0.compactMap(Event.init(rawValue:))) } ?? Self.defaultEvents
        )
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(isEnabled, forKey: .isEnabled)
        try container.encode(events.map(\.rawValue).sorted(), forKey: .events)
    }
}

/// Panel and control preferences, stored apart from AppSettings so adding
/// one never risks the saved pairing.
public struct Preferences: Codable, Equatable, Sendable {
    public static let storageKey = "couchpad.preferences.v1"
    public static let skipChoices = [10, 15, 30, 45, 60]

    public let skipSeconds: Int
    /// Close the remote when clicking elsewhere.
    public let hideAutomatically: Bool
    public let notifications: NotificationPreferences
    /// Look up app icons through Apple's App Store lookup.
    public let fetchAppIcons: Bool

    public init(skipSeconds: Int = 30, hideAutomatically: Bool = true,
                notifications: NotificationPreferences = NotificationPreferences(), fetchAppIcons: Bool = true) {
        self.skipSeconds = Self.skipChoices.contains(skipSeconds) ? skipSeconds : 30
        self.hideAutomatically = hideAutomatically
        self.notifications = notifications
        self.fetchAppIcons = fetchAppIcons
    }

    public func with(skipSeconds: Int? = nil, hideAutomatically: Bool? = nil,
                     notifications: NotificationPreferences? = nil, fetchAppIcons: Bool? = nil) -> Preferences {
        Preferences(skipSeconds: skipSeconds ?? self.skipSeconds,
                    hideAutomatically: hideAutomatically ?? self.hideAutomatically,
                    notifications: notifications ?? self.notifications,
                    fetchAppIcons: fetchAppIcons ?? self.fetchAppIcons)
    }

    private enum CodingKeys: String, CodingKey { case skipSeconds, hideAutomatically, notifications, fetchAppIcons }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            skipSeconds: try container.decodeIfPresent(Int.self, forKey: .skipSeconds) ?? 30,
            hideAutomatically: try container.decodeIfPresent(Bool.self, forKey: .hideAutomatically) ?? true,
            notifications: try container.decodeIfPresent(NotificationPreferences.self, forKey: .notifications)
                ?? NotificationPreferences(),
            fetchAppIcons: try container.decodeIfPresent(Bool.self, forKey: .fetchAppIcons) ?? true
        )
    }

    /// Loads preferences; anything missing or unreadable falls back to defaults.
    public static func load(from store: KeyValueStore) -> Preferences {
        guard let data = store.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode(Preferences.self, from: data) else { return Preferences() }
        return decoded
    }

    public func save(to store: KeyValueStore) throws {
        store.set(try JSONEncoder().encode(self), forKey: Self.storageKey)
    }
}
