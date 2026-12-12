import Foundation
import Testing
@testable import CouchpadCore

private final class MemoryStore: KeyValueStore {
    var values: [String: Any] = [:]
    func data(forKey key: String) -> Data? { values[key] as? Data }
    func set(_ value: Any?, forKey key: String) { values[key] = value }
}

struct PreferencesTests {
    @Test("Nothing saved gives the defaults")
    func defaults() {
        let prefs = Preferences.load(from: MemoryStore())
        #expect(prefs == Preferences())
        #expect(prefs.skipSeconds == 30)
        #expect(prefs.hideAutomatically)
        #expect(!prefs.notifications.isEnabled)
        #expect(prefs.fetchAppIcons)
    }

    @Test("Missing and unknown fields fall back instead of failing")
    func partial() throws {
        let json = #"{"skipSeconds":15,"notifications":{"events":["connected","fromTheFuture"]}}"#
        let prefs = try JSONDecoder().decode(Preferences.self, from: Data(json.utf8))
        #expect(prefs.skipSeconds == 15)
        #expect(prefs.hideAutomatically)
        #expect(prefs.notifications.events == [.connected])
    }

    @Test("Unreadable data gives the defaults")
    func garbage() {
        let store = MemoryStore()
        store.set(Data("not json".utf8), forKey: Preferences.storageKey)
        #expect(Preferences.load(from: store) == Preferences())
    }

    @Test("Skip interval only takes listed values")
    func skipClamp() {
        #expect(Preferences(skipSeconds: 7).skipSeconds == 30)
        #expect(Preferences().with(skipSeconds: 60).skipSeconds == 60)
    }

    @Test("Saves and loads")
    func roundTrip() throws {
        let store = MemoryStore()
        let prefs = Preferences(skipSeconds: 10, hideAutomatically: false,
                                notifications: NotificationPreferences(isEnabled: true, events: [.reconnected]),
                                fetchAppIcons: false)
        try prefs.save(to: store)
        #expect(Preferences.load(from: store) == prefs)
    }

    @Test("Notifications post only when allowed and the event is on")
    func notificationRules() {
        let off = NotificationPreferences()
        #expect(!off.shouldPost(.pairingCompleted))
        #expect(off.enabledCount == 0)
        let on = off.with(isEnabled: true)
        #expect(on.shouldPost(.pairingCompleted))
        #expect(!on.shouldPost(.connected))
        #expect(on.enabledCount == 3)
        #expect(on.setting(.connected, on: true).shouldPost(.connected))
        #expect(!on.setting(.pairingCompleted, on: false).shouldPost(.pairingCompleted))
    }
}
