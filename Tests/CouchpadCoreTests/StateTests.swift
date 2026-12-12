import Foundation
import Testing
@testable import CouchpadCore

struct TrackpadGestureTests {
    @Test("Pointer travel emits one arrow per step on the dominant axis")
    func pointerSteps() {
        let start = TrackpadGestures(speed: 1)
        let (afterRight, right) = start.movePointer(dx: 130, dy: 10)
        #expect(right == [.right, .right])
        let (_, up) = afterRight.movePointer(dx: 0, dy: -65)
        #expect(up == [.up])
    }

    @Test("Small movements accumulate until they reach a step")
    func accumulates() {
        var state = TrackpadGestures(speed: 1)
        var commands: [RemoteCommand] = []
        for _ in 0..<7 {
            let (next, emitted) = state.movePointer(dx: -10, dy: 0)
            state = next
            commands += emitted
        }
        #expect(commands == [.left])
    }

    @Test("Higher speed needs less travel")
    func speedScales() {
        let (_, slow) = TrackpadGestures(speed: 1).movePointer(dx: 40, dy: 0)
        let (_, fast) = TrackpadGestures(speed: 2).movePointer(dx: 40, dy: 0)
        #expect(slow.isEmpty)
        #expect(fast == [.right])
    }

    @Test("Two-finger swipe right is Back and left is Home, on release")
    func horizontalSwipes() {
        let (right, during) = TrackpadGestures(speed: 1).scroll(fingerDX: 70, fingerDY: 5)
        #expect(during.isEmpty)
        #expect(right.endScroll().1 == [.back])

        let (left, _) = TrackpadGestures(speed: 1).scroll(fingerDX: -70, fingerDY: 0)
        #expect(left.endScroll().1 == [.home])

        let (short, _) = TrackpadGestures(speed: 1).scroll(fingerDX: 20, fingerDY: 0)
        #expect(short.endScroll().1.isEmpty)
    }

    @Test("Two-finger vertical movement steps the volume while moving")
    func verticalVolume() {
        let (state, up) = TrackpadGestures(speed: 1).scroll(fingerDX: 0, fingerDY: 65)
        #expect(up == [.volumeUp, .volumeUp])
        let (_, down) = state.scroll(fingerDX: 20, fingerDY: -40)
        #expect(down == [.volumeDown])
        #expect(state.endScroll().0.scrollAxis == nil)
    }

    @Test("Speed is clamped to a sane range")
    func speedClamp() {
        #expect(TrackpadGestures(speed: 0).speed == 0.25)
        #expect(TrackpadGestures(speed: 99).speed == 4)
    }
}

struct ReconnectPolicyTests {
    @Test("Delays double and cap at the maximum")
    func backoff() {
        let policy = ReconnectPolicy(initial: 2, maximum: 30)
        #expect((0..<6).map(policy.delay(forAttempt:)) == [2, 4, 8, 16, 30, 30])
    }
}

struct SettingsStoreTests {
    @Test("A fresh store returns defaults with example macros")
    func fresh() {
        let result = SettingsStore(store: InMemoryStore()).load()
        #expect(result == .fresh(AppSettings()))
        #expect(result.settings.macros.count == 3)
    }

    @Test("Saved settings load back identically")
    func roundTrip() throws {
        let store = SettingsStore(store: InMemoryStore())
        let device = SavedDevice(id: "X", name: "Living Room", address: "1.2.3.4", mac: "aa",
                                 airplayID: "AA", hasAirPlayPairing: true)
        let settings = AppSettings()
            .with(device: .some(device), trackpadSpeed: 1.5, pinnedOutputs: ["K": "Kitchen"],
                  favoriteOutputID: .some("K"))
        try store.save(settings)
        #expect(store.load() == .loaded(settings))
    }

    @Test("Corrupt data falls back to defaults and says why")
    func corrupt() {
        let backing = InMemoryStore()
        backing.set(Data("nope".utf8), forKey: SettingsStore.storageKey)
        guard case .recovered(let settings, let reason) = SettingsStore(store: backing).load() else {
            Issue.record("expected recovery")
            return
        }
        #expect(settings == AppSettings())
        #expect(!reason.isEmpty)
    }

    @Test("Removing a macro also removes its shortcut")
    func removeMacro() throws {
        let macro = Macro.examples[0]
        let combo = KeyCombo(keyCode: KeyCombo.Key.a, modifiers: KeyCombo.Modifier.command | KeyCombo.Modifier.option)
        let settings = AppSettings().with(shortcuts: try ShortcutMap.defaults.binding(combo, to: .macro(macro.id)))
        let removed = settings.removingMacro(id: macro.id)
        #expect(!removed.macros.contains { $0.id == macro.id })
        #expect(removed.shortcuts.combo(for: .macro(macro.id)) == nil)
    }

    @Test("The favorite star toggles off and keeps the pin")
    func favoriteToggle() {
        let starred = AppSettings().togglingFavoriteOutput(id: "K", name: "Kitchen")
        #expect(starred.favoriteOutputID == "K")
        #expect(starred.pinnedOutputs == ["K": "Kitchen"])

        let cleared = starred.togglingFavoriteOutput(id: "K", name: "Kitchen")
        #expect(cleared.favoriteOutputID == nil)
        #expect(cleared.pinnedOutputs == ["K": "Kitchen"])

        let moved = starred.togglingFavoriteOutput(id: "B", name: "Bedroom")
        #expect(moved.favoriteOutputID == "B")
    }

    @Test("Unpinning the favorite clears the star; unpinning another keeps it")
    func unpin() {
        let settings = AppSettings()
            .togglingFavoriteOutput(id: "K", name: "Kitchen")
            .togglingPinnedOutput(id: "B", name: "Bedroom")
        #expect(settings.pinnedOutputs.count == 2)
        let unpinOther = settings.togglingPinnedOutput(id: "B", name: "Bedroom")
        #expect(unpinOther.favoriteOutputID == "K")
        let unpinFavorite = settings.togglingPinnedOutput(id: "K", name: "Kitchen")
        #expect(unpinFavorite.favoriteOutputID == nil)
        #expect(unpinFavorite.pinnedOutputs == ["B": "Bedroom"])
    }

    @Test("Upsert replaces by id or appends")
    func upsert() {
        let settings = AppSettings()
        let renamed = settings.macros[0].with(name: "Film")
        #expect(settings.upserting(renamed).macros[0].name == "Film")
        #expect(settings.upserting(renamed).macros.count == 3)
        #expect(settings.upserting(Macro(name: "New", steps: [.button(.home)])).macros.count == 4)
    }
}

struct ModelTests {
    private let tv = SavedDevice(id: "TV", name: "Living Room", address: "", mac: nil,
                                 airplayID: "TVAP", hasAirPlayPairing: true)

    private func device(_ id: String, _ name: String, appleTV: Bool = false) -> DiscoveredDevice {
        DiscoveredDevice(id: id, name: name, address: "", model: "", mac: nil, isAppleTV: appleTV, airplayID: id)
    }

    @Test("Output list puts TV speakers first, then pinned, then the rest by name")
    func outputOrdering() {
        let list = AudioOutput.list(
            tv: tv,
            discovered: [device("B", "Bedroom"), device("K", "Kitchen"), device("O", "Office TV", appleTV: true)],
            activeIDs: ["TVAP", "K"],
            pinned: ["K": "Kitchen", "Z": "Zoo Speaker"]
        )
        #expect(list.map(\.name) == ["TV Speakers", "Kitchen", "Zoo Speaker", "Bedroom"])
        #expect(list.filter(\.isActive).map(\.id) == ["TVAP", "K"])
        #expect(list[0].isTVSpeakers)
    }

    @Test("App search ignores case and accents and matches bundle ids")
    func appFilter() {
        let apps = [TVApp(id: "com.netflix.Netflix", name: "Netflix"),
                    TVApp(id: "com.apple.TVMusic", name: "Música"),
                    TVApp(id: "com.plexapp.plex", name: "Plex")]
        #expect(TVApp.filter(apps, query: "").map(\.name) == ["Música", "Netflix", "Plex"])
        #expect(TVApp.filter(apps, query: "musica").map(\.name) == ["Música"])
        #expect(TVApp.filter(apps, query: "plexapp").map(\.name) == ["Plex"])
    }
}
