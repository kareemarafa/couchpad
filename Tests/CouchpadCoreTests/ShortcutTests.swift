import Foundation
import Testing
@testable import CouchpadCore

private typealias M = KeyCombo.Modifier
private typealias K = KeyCombo.Key

struct ShortcutTests {
    @Test("There are 24 default shortcuts and no two share a combo")
    func defaultsAreUnique() {
        let defaults = ShortcutMap.defaults
        #expect(defaults.bindings.count == 24)
        #expect(Set(defaults.bindings.values).count == 24)
        let allHaveModifier = defaults.bindings.values.allSatisfy { $0.hasRequiredModifier }
        #expect(allHaveModifier)
    }

    @Test("Every default action appears in exactly one settings section")
    func sectionsCoverDefaults() {
        let listed = ShortcutMap.sections.flatMap(\.actions)
        #expect(Set(listed).count == listed.count)
        #expect(Set(ShortcutMap.defaults.bindings.keys).isSubset(of: Set(listed)))
    }

    @Test("Display strings use Apple's modifier order", arguments: [
        (KeyCombo(keyCode: K.upArrow, modifiers: M.control | M.option), "⌃⌥↑"),
        (KeyCombo(keyCode: K.h, modifiers: M.option | M.shift), "⌥⇧H"),
        (KeyCombo(keyCode: K.space, modifiers: M.control | M.option), "⌃⌥Space"),
        (KeyCombo(keyCode: K.comma, modifiers: M.command | M.shift | M.control), "⌃⇧⌘,"),
        (KeyCombo(keyCode: 0x60, modifiers: M.option), "⌥F5")
    ])
    func displayString(combo: KeyCombo, expected: String) {
        #expect(combo.displayString == expected)
    }

    @Test("Binding a combo another action owns is refused")
    func conflictIsRefused() {
        let taken = ShortcutMap.defaults.combo(for: .command(.home))!
        #expect(throws: ShortcutConflictError.alreadyUsed(by: .command(.home))) {
            try ShortcutMap.defaults.binding(taken, to: .command(.select))
        }
    }

    @Test("A combo without ⌘ ⌥ or ⌃ is refused")
    func modifierRequired() {
        let shiftOnly = KeyCombo(keyCode: K.a, modifiers: M.shift)
        #expect(throws: ShortcutConflictError.missingModifier) {
            try ShortcutMap.defaults.binding(shiftOnly, to: .command(.select))
        }
    }

    @Test("Rebinding returns a new map and leaves the original alone")
    func rebindingIsImmutable() throws {
        let combo = KeyCombo(keyCode: K.a, modifiers: M.command | M.option)
        let original = ShortcutMap.defaults
        let updated = try original.binding(combo, to: .command(.select))
        #expect(updated.combo(for: .command(.select)) == combo)
        #expect(original.combo(for: .command(.select)) != combo)
        #expect(updated.action(for: combo) == .command(.select))
    }

    @Test("Rebinding an action to its own combo is allowed")
    func rebindSameCombo() throws {
        let combo = ShortcutMap.defaults.combo(for: .command(.home))!
        let updated = try ShortcutMap.defaults.binding(combo, to: .command(.home))
        #expect(updated == ShortcutMap.defaults)
    }

    @Test("Maps survive an encode/decode round trip, macros included")
    func codableRoundTrip() throws {
        let macroID = UUID()
        let map = try ShortcutMap.defaults
            .binding(KeyCombo(keyCode: K.a, modifiers: M.command | M.option), to: .macro(macroID))
            .removing(.command(.mute))
        let data = try JSONEncoder().encode(map)
        let decoded = try JSONDecoder().decode(ShortcutMap.self, from: data)
        #expect(decoded == map)
        #expect(decoded.combo(for: .command(.mute)) == nil)
    }
}
