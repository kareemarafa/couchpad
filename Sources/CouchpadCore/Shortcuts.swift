import Foundation

/// Something a global keyboard shortcut can trigger.
public enum ShortcutAction: Codable, Hashable, Sendable {
    case command(RemoteCommand)
    case trackpadMode
    case toggleFavoriteOutput
    case macro(UUID)

    public var title: String {
        switch self {
        case .command(let command): return command.title
        case .trackpadMode: return "Trackpad Mode"
        case .toggleFavoriteOutput: return "Toggle Favorite Device"
        case .macro: return "Macro"
        }
    }

    /// Stable string key, used for hot-key registration bookkeeping.
    public var key: String {
        switch self {
        case .command(let command): return "command.\(command.rawValue)"
        case .trackpadMode: return "trackpad"
        case .toggleFavoriteOutput: return "favoriteOutput"
        case .macro(let id): return "macro.\(id.uuidString)"
        }
    }
}

/// Grouping used by the Settings shortcut editor.
public struct ShortcutSection: Sendable {
    public let title: String
    public let actions: [ShortcutAction]
}

public enum ShortcutConflictError: Error, Equatable {
    case missingModifier
    case alreadyUsed(by: ShortcutAction)
}

/// Immutable mapping of actions to key combos. Every change returns a new map.
public struct ShortcutMap: Codable, Equatable, Sendable {
    public let bindings: [ShortcutAction: KeyCombo]

    public init(bindings: [ShortcutAction: KeyCombo]) {
        self.bindings = bindings
    }

    public func combo(for action: ShortcutAction) -> KeyCombo? {
        bindings[action]
    }

    public func action(for combo: KeyCombo) -> ShortcutAction? {
        bindings.first { $0.value == combo }?.key
    }

    /// Returns a new map with `combo` bound to `action`, or throws if the
    /// combo has no ⌘/⌥/⌃ or another action already owns it.
    public func binding(_ combo: KeyCombo, to action: ShortcutAction) throws -> ShortcutMap {
        guard combo.hasRequiredModifier else { throw ShortcutConflictError.missingModifier }
        if let owner = self.action(for: combo), owner != action {
            throw ShortcutConflictError.alreadyUsed(by: owner)
        }
        return ShortcutMap(bindings: bindings.merging([action: combo]) { _, new in new })
    }

    public func removing(_ action: ShortcutAction) -> ShortcutMap {
        ShortcutMap(bindings: bindings.filter { $0.key != action })
    }

    // MARK: Codable — dictionaries with enum keys encode as arrays, so store pairs.

    private struct Entry: Codable {
        let action: ShortcutAction
        let combo: KeyCombo
    }

    public init(from decoder: Decoder) throws {
        let entries = try decoder.singleValueContainer().decode([Entry].self)
        self.bindings = Dictionary(entries.map { ($0.action, $0.combo) }) { first, _ in first }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        let entries = bindings
            .map { Entry(action: $0.key, combo: $0.value) }
            .sorted { $0.action.key < $1.action.key }
        try container.encode(entries)
    }
}

extension ShortcutMap {
    private typealias M = KeyCombo.Modifier
    private typealias K = KeyCombo.Key

    private static func combo(_ key: UInt32, _ modifiers: UInt32) -> KeyCombo {
        KeyCombo(keyCode: key, modifiers: modifiers)
    }

    /// The 24 default global shortcuts.
    public static let defaults = ShortcutMap(bindings: [
        // Navigation
        .command(.up): combo(K.upArrow, M.option),
        .command(.down): combo(K.downArrow, M.option),
        .command(.left): combo(K.leftArrow, M.option),
        .command(.right): combo(K.rightArrow, M.option),
        .command(.select): combo(K.returnKey, M.option),
        .command(.back): combo(K.delete, M.control | M.option),
        .command(.home): combo(K.h, M.option),
        .command(.controlCenter): combo(K.h, M.option | M.shift),
        .command(.appSwitcher): combo(K.h, M.control | M.option),
        .trackpadMode: combo(K.t, M.option),
        // Playback and volume
        .command(.playPause): combo(K.space, M.control | M.option),
        .command(.previous): combo(K.leftBracket, M.option),
        .command(.next): combo(K.rightBracket, M.option),
        .command(.skipBackward): combo(K.leftArrow, M.control | M.option),
        .command(.skipForward): combo(K.rightArrow, M.control | M.option),
        .command(.volumeUp): combo(K.upArrow, M.control | M.option),
        .command(.volumeDown): combo(K.downArrow, M.control | M.option),
        .command(.mute): combo(K.m, M.option),
        // Power and more
        .command(.wake): combo(K.p, M.control | M.option),
        .command(.sleep): combo(K.s, M.control | M.option),
        .command(.screensaver): combo(K.z, M.control | M.option),
        .command(.tvSettings): combo(K.comma, M.control | M.option),
        .command(.channelUp): combo(K.pageUp, M.option),
        .command(.channelDown): combo(K.pageDown, M.option)
    ])

    /// Sections shown in Settings, in display order.
    public static let sections: [ShortcutSection] = [
        ShortcutSection(title: "Navigation", actions: [
            .command(.up), .command(.down), .command(.left), .command(.right),
            .command(.select), .command(.back), .command(.home),
            .command(.controlCenter), .command(.appSwitcher), .trackpadMode
        ]),
        ShortcutSection(title: "Playback & Volume", actions: [
            .command(.playPause), .command(.previous), .command(.next),
            .command(.skipBackward), .command(.skipForward),
            .command(.volumeUp), .command(.volumeDown), .command(.mute)
        ]),
        ShortcutSection(title: "Power & More", actions: [
            .command(.wake), .command(.sleep), .command(.screensaver),
            .command(.tvSettings), .command(.channelUp), .command(.channelDown)
        ]),
        ShortcutSection(title: "Audio", actions: [.toggleFavoriteOutput])
    ]
}
