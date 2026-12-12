import Foundation

/// A key plus modifiers, stored in Carbon terms so it can be handed to
/// `RegisterEventHotKey` without conversion.
public struct KeyCombo: Codable, Hashable, Sendable {
    public let keyCode: UInt32
    public let modifiers: UInt32

    public init(keyCode: UInt32, modifiers: UInt32) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    /// Carbon modifier flags (values from HIToolbox/Events.h).
    public enum Modifier {
        public static let command: UInt32 = 1 << 8
        public static let shift: UInt32 = 1 << 9
        public static let option: UInt32 = 1 << 11
        public static let control: UInt32 = 1 << 12
    }

    /// Virtual key codes used by the default shortcuts (kVK_* values).
    public enum Key {
        public static let a: UInt32 = 0x00
        public static let s: UInt32 = 0x01
        public static let h: UInt32 = 0x04
        public static let z: UInt32 = 0x06
        public static let t: UInt32 = 0x11
        public static let rightBracket: UInt32 = 0x1E
        public static let leftBracket: UInt32 = 0x21
        public static let p: UInt32 = 0x23
        public static let returnKey: UInt32 = 0x24
        public static let comma: UInt32 = 0x2B
        public static let m: UInt32 = 0x2E
        public static let space: UInt32 = 0x31
        public static let delete: UInt32 = 0x33
        public static let escape: UInt32 = 0x35
        public static let pageUp: UInt32 = 0x74
        public static let pageDown: UInt32 = 0x79
        public static let leftArrow: UInt32 = 0x7B
        public static let rightArrow: UInt32 = 0x7C
        public static let downArrow: UInt32 = 0x7D
        public static let upArrow: UInt32 = 0x7E
    }

    /// True when at least one of ⌘ ⌥ ⌃ is held; a global shortcut without
    /// one of them would swallow ordinary typing.
    public var hasRequiredModifier: Bool {
        modifiers & (Modifier.command | Modifier.option | Modifier.control) != 0
    }

    /// Human-readable form such as "⌃⌥↑".
    public var displayString: String {
        modifierSymbols + Self.keyName(for: keyCode)
    }

    private var modifierSymbols: String {
        // Apple's conventional order: ⌃ ⌥ ⇧ ⌘
        let ordered: [(UInt32, String)] = [
            (Modifier.control, "⌃"), (Modifier.option, "⌥"),
            (Modifier.shift, "⇧"), (Modifier.command, "⌘")
        ]
        return ordered.filter { modifiers & $0.0 != 0 }.map(\.1).joined()
    }

    private static let specialKeyNames: [UInt32: String] = [
        Key.returnKey: "↩", Key.space: "Space", Key.delete: "⌫", Key.escape: "⎋",
        Key.leftArrow: "←", Key.rightArrow: "→", Key.upArrow: "↑", Key.downArrow: "↓",
        Key.pageUp: "⇞", Key.pageDown: "⇟", 0x30: "⇥", 0x75: "⌦", 0x73: "↖", 0x77: "↘"
    ]

    /// ANSI layout letters/digits/punctuation by key code.
    private static let printableKeyNames: [UInt32: String] = {
        let pairs: [(UInt32, String)] = [
            (0x00, "A"), (0x01, "S"), (0x02, "D"), (0x03, "F"), (0x04, "H"), (0x05, "G"),
            (0x06, "Z"), (0x07, "X"), (0x08, "C"), (0x09, "V"), (0x0B, "B"), (0x0C, "Q"),
            (0x0D, "W"), (0x0E, "E"), (0x0F, "R"), (0x10, "Y"), (0x11, "T"), (0x12, "1"),
            (0x13, "2"), (0x14, "3"), (0x15, "4"), (0x16, "6"), (0x17, "5"), (0x18, "="),
            (0x19, "9"), (0x1A, "7"), (0x1B, "-"), (0x1C, "8"), (0x1D, "0"), (0x1E, "]"),
            (0x1F, "O"), (0x20, "U"), (0x21, "["), (0x22, "I"), (0x23, "P"), (0x25, "L"),
            (0x26, "J"), (0x27, "'"), (0x28, "K"), (0x29, ";"), (0x2A, "\\"), (0x2B, ","),
            (0x2C, "/"), (0x2D, "N"), (0x2E, "M"), (0x2F, "."), (0x32, "`")
        ]
        return Dictionary(uniqueKeysWithValues: pairs)
    }()

    private static let functionKeyCodes: [UInt32] = [
        0x7A, 0x78, 0x63, 0x76, 0x60, 0x61, 0x62, 0x64, 0x65, 0x6D, 0x67, 0x6F
    ]

    public static func keyName(for keyCode: UInt32) -> String {
        if let name = specialKeyNames[keyCode] ?? printableKeyNames[keyCode] {
            return name
        }
        if let index = functionKeyCodes.firstIndex(of: keyCode) {
            return "F\(index + 1)"
        }
        return "Key \(keyCode)"
    }
}
