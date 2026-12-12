import Foundation

public enum MacroStep: Codable, Hashable, Sendable {
    case button(RemoteCommand)
    case launchApp(bundleID: String, name: String)
    case typeText(String)
    case wait(seconds: Double)

    public static let maxWaitSeconds: Double = 60

    public var summary: String {
        switch self {
        case .button(let command): return command.title
        case .launchApp(_, let name): return "Launch \(name)"
        case .typeText(let text): return "Type “\(text)”"
        case .wait(let seconds): return "Wait \(Self.format(seconds))s"
        }
    }

    public var symbol: String {
        switch self {
        case .button(let command): return command.symbol
        case .launchApp: return "arrow.up.forward.app"
        case .typeText: return "keyboard"
        case .wait: return "clock"
        }
    }

    private static func format(_ seconds: Double) -> String {
        seconds == seconds.rounded() ? String(Int(seconds)) : String(format: "%.1f", seconds)
    }
}

/// A check that must pass before any step of a macro runs.
public enum MacroCondition: Codable, Hashable, Sendable {
    case currentAppIs(bundleID: String, name: String)
    case currentAppIsNot(bundleID: String, name: String)

    public var summary: String {
        switch self {
        case .currentAppIs(_, let name): return "Current app is \(name)"
        case .currentAppIsNot(_, let name): return "Current app is not \(name)"
        }
    }

    public var isNegated: Bool {
        if case .currentAppIsNot = self { return true }
        return false
    }
}

public struct Macro: Hashable, Identifiable, Sendable {
    public let id: UUID
    public let name: String
    /// All must hold for the macro to run.
    public let conditions: [MacroCondition]
    public let steps: [MacroStep]
    /// SF Symbol picked for the macro; nil means one is chosen from its name.
    public let symbol: String?

    public init(id: UUID = UUID(), name: String, conditions: [MacroCondition] = [],
                steps: [MacroStep], symbol: String? = nil) {
        self.id = id
        self.name = name
        self.conditions = conditions
        self.steps = steps
        self.symbol = symbol
    }

    public func with(name: String? = nil, conditions: [MacroCondition]? = nil,
                     steps: [MacroStep]? = nil, symbol: String?? = nil) -> Macro {
        Macro(
            id: id,
            name: name ?? self.name,
            conditions: conditions ?? self.conditions,
            steps: steps ?? self.steps,
            symbol: symbol ?? self.symbol
        )
    }

    /// The icon to show: the chosen one, or one that fits the name.
    public var displaySymbol: String {
        if let symbol { return symbol }
        let lower = name.lowercased()
        let guesses: [(String, String)] = [
            ("night", "moon.zzz.fill"), ("sleep", "moon.zzz.fill"), ("movie", "popcorn.fill"),
            ("film", "popcorn.fill"), ("skip", "forward.fill"), ("music", "music.note"),
            ("game", "gamecontroller.fill"), ("morning", "sun.max.fill"), ("news", "newspaper.fill")
        ]
        return guesses.first { lower.contains($0.0) }?.1 ?? "bolt.fill"
    }

    public static let symbolChoices = [
        "bolt.fill", "popcorn.fill", "forward.fill", "moon.zzz.fill", "sun.max.fill", "music.note",
        "gamecontroller.fill", "tv.fill", "play.fill", "sparkles", "star.fill", "house.fill"
    ]

    public enum ValidationError: Error, Equatable {
        case emptyName
        case noSteps
        case invalidWait(index: Int)
        case emptyText(index: Int)
    }

    public func validate() throws {
        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { throw ValidationError.emptyName }
        if steps.isEmpty { throw ValidationError.noSteps }
        for (index, step) in steps.enumerated() {
            switch step {
            case .wait(let seconds) where seconds <= 0 || seconds > MacroStep.maxWaitSeconds:
                throw ValidationError.invalidWait(index: index)
            case .typeText(let text) where text.isEmpty:
                throw ValidationError.emptyText(index: index)
            default:
                continue
            }
        }
    }
}

/// Pure helpers for editing a step list without mutation.
public enum StepList {
    public static func moving(_ steps: [MacroStep], from index: Int, by offset: Int) -> [MacroStep] {
        let target = index + offset
        guard steps.indices.contains(index), steps.indices.contains(target) else { return steps }
        var copy = steps
        copy.swapAt(index, target)
        return copy
    }

    public static func removing(_ steps: [MacroStep], at index: Int) -> [MacroStep] {
        guard steps.indices.contains(index) else { return steps }
        return steps.enumerated().filter { $0.offset != index }.map(\.element)
    }

    public static func replacing(_ steps: [MacroStep], at index: Int, with step: MacroStep) -> [MacroStep] {
        guard steps.indices.contains(index) else { return steps }
        return steps.enumerated().map { $0.offset == index ? step : $0.element }
    }
}

extension Macro {
    /// Starter macros shown on first launch.
    public static let examples: [Macro] = [
        Macro(
            name: "Movie Night",
            conditions: [.currentAppIsNot(bundleID: "com.plexapp.plex", name: "Plex")],
            steps: [
                .button(.wake), .wait(seconds: 2), .launchApp(bundleID: "com.plexapp.plex", name: "Plex"),
                .button(.volumeUp)
            ]
        ),
        Macro(
            name: "Skip Intro",
            conditions: [.currentAppIs(bundleID: "com.netflix.Netflix", name: "Netflix")],
            steps: [.button(.select)]
        ),
        Macro(name: "Good Night", steps: [.button(.home), .wait(seconds: 1), .button(.sleep)])
    ]
}

// Saved macros from before multiple conditions stored a single optional
// `condition`; read it as a one-item list so nothing saved is lost.
extension Macro: Codable {
    private enum CodingKeys: String, CodingKey {
        case id, name, conditions, condition, steps, symbol
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let conditions: [MacroCondition]
        if let list = try container.decodeIfPresent([MacroCondition].self, forKey: .conditions) {
            conditions = list
        } else {
            conditions = try container.decodeIfPresent(MacroCondition.self, forKey: .condition).map { [$0] } ?? []
        }
        self.init(
            id: try container.decode(UUID.self, forKey: .id),
            name: try container.decode(String.self, forKey: .name),
            conditions: conditions,
            steps: try container.decode([MacroStep].self, forKey: .steps),
            symbol: try container.decodeIfPresent(String.self, forKey: .symbol)
        )
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(conditions, forKey: .conditions)
        try container.encode(steps, forKey: .steps)
        try container.encodeIfPresent(symbol, forKey: .symbol)
    }
}
