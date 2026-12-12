import Foundation

/// Storage for non-secret preferences. `UserDefaults` in the app, a dictionary in tests.
public protocol KeyValueStore: AnyObject {
    func data(forKey key: String) -> Data?
    func set(_ value: Any?, forKey key: String)
}

extension UserDefaults: KeyValueStore {}

public final class InMemoryStore: KeyValueStore {
    private var values: [String: Any] = [:]
    public init() {}
    public func data(forKey key: String) -> Data? { values[key] as? Data }
    public func set(_ value: Any?, forKey key: String) { values[key] = value }
}

/// Everything Couchpad remembers between launches, except pairing credentials.
public struct AppSettings: Codable, Equatable, Sendable {
    public let device: SavedDevice?
    public let shortcuts: ShortcutMap
    public let shortcutsEnabled: Bool
    public let macros: [Macro]
    public let trackpadSpeed: Double
    /// AirPlay id → display name of outputs pinned to the audio list.
    public let pinnedOutputs: [String: String]
    public let favoriteOutputID: String?

    public init(device: SavedDevice? = nil, shortcuts: ShortcutMap = .defaults,
                shortcutsEnabled: Bool = true, macros: [Macro] = Macro.examples,
                trackpadSpeed: Double = 1, pinnedOutputs: [String: String] = [:],
                favoriteOutputID: String? = nil) {
        self.device = device
        self.shortcuts = shortcuts
        self.shortcutsEnabled = shortcutsEnabled
        self.macros = macros
        self.trackpadSpeed = trackpadSpeed
        self.pinnedOutputs = pinnedOutputs
        self.favoriteOutputID = favoriteOutputID
    }

    public func with(
        device: SavedDevice?? = nil, shortcuts: ShortcutMap? = nil, shortcutsEnabled: Bool? = nil,
        macros: [Macro]? = nil, trackpadSpeed: Double? = nil,
        pinnedOutputs: [String: String]? = nil, favoriteOutputID: String?? = nil
    ) -> AppSettings {
        AppSettings(
            device: device ?? self.device,
            shortcuts: shortcuts ?? self.shortcuts,
            shortcutsEnabled: shortcutsEnabled ?? self.shortcutsEnabled,
            macros: macros ?? self.macros,
            trackpadSpeed: trackpadSpeed ?? self.trackpadSpeed,
            pinnedOutputs: pinnedOutputs ?? self.pinnedOutputs,
            favoriteOutputID: favoriteOutputID ?? self.favoriteOutputID
        )
    }

    /// Returns settings with `macro` inserted or replaced (matched by id).
    public func upserting(_ macro: Macro) -> AppSettings {
        let exists = macros.contains { $0.id == macro.id }
        let updated = exists ? macros.map { $0.id == macro.id ? macro : $0 } : macros + [macro]
        return with(macros: updated)
    }

    /// Star an output as the favorite (pinning it), or clear the star if it's
    /// already the favorite. The pin stays when the star is cleared.
    public func togglingFavoriteOutput(id: String, name: String) -> AppSettings {
        if favoriteOutputID == id {
            return with(favoriteOutputID: .some(nil))
        }
        let pinned = pinnedOutputs.merging([id: name]) { _, new in new }
        return with(pinnedOutputs: pinned, favoriteOutputID: .some(id))
    }

    /// Pin or unpin an output. Unpinning the favorite also clears the star.
    public func togglingPinnedOutput(id: String, name: String) -> AppSettings {
        guard pinnedOutputs[id] == nil else {
            let favorite: String?? = favoriteOutputID == id ? .some(nil) : nil
            return with(pinnedOutputs: pinnedOutputs.filter { $0.key != id }, favoriteOutputID: favorite)
        }
        return with(pinnedOutputs: pinnedOutputs.merging([id: name]) { _, new in new })
    }

    /// Removes a macro and its shortcut together.
    public func removingMacro(id: UUID) -> AppSettings {
        with(shortcuts: shortcuts.removing(.macro(id)), macros: macros.filter { $0.id != id })
    }
}

public final class SettingsStore {
    public static let storageKey = "couchpad.settings.v1"
    private let store: KeyValueStore

    public init(store: KeyValueStore) {
        self.store = store
    }

    public enum LoadResult: Equatable {
        case fresh(AppSettings)
        case loaded(AppSettings)
        /// Saved data could not be read; defaults are returned and the reason kept.
        case recovered(AppSettings, reason: String)

        public var settings: AppSettings {
            switch self {
            case .fresh(let settings), .loaded(let settings), .recovered(let settings, _): return settings
            }
        }
    }

    public func load() -> LoadResult {
        guard let data = store.data(forKey: Self.storageKey) else { return .fresh(AppSettings()) }
        do {
            return .loaded(try JSONDecoder().decode(AppSettings.self, from: data))
        } catch {
            return .recovered(AppSettings(), reason: error.localizedDescription)
        }
    }

    public func save(_ settings: AppSettings) throws {
        store.set(try JSONEncoder().encode(settings), forKey: Self.storageKey)
    }
}
