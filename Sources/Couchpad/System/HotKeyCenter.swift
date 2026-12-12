import Carbon.HIToolbox
import CouchpadCore
import Foundation
import os

/// Registers global shortcuts with Carbon's hot-key API, which needs no
/// Accessibility permission. All calls must be made on the main thread.
final class HotKeyCenter {
    static let shared = HotKeyCenter()
    private static let log = Logger(subsystem: "app.couchpad", category: "hotkeys")
    private static let signature: OSType = 0x4350_4144 // 'CPAD'

    private var handlerRef: EventHandlerRef?
    private var registered: [UInt32: (ref: EventHotKeyRef, action: ShortcutAction)] = [:]
    private var onAction: ((ShortcutAction) -> Void)?

    /// Combos the system refused (usually taken by another app).
    private(set) var failed: [ShortcutAction] = []

    private init() {}

    func activate(_ map: ShortcutMap, onAction: @escaping (ShortcutAction) -> Void) {
        installHandlerIfNeeded()
        unregisterAll()
        self.onAction = onAction
        var nextID: UInt32 = 1
        var failures: [ShortcutAction] = []
        for (action, combo) in map.bindings {
            var ref: EventHotKeyRef?
            let hotKeyID = EventHotKeyID(signature: Self.signature, id: nextID)
            let status = RegisterEventHotKey(combo.keyCode, combo.modifiers, hotKeyID,
                                             GetApplicationEventTarget(), 0, &ref)
            if status == noErr, let ref {
                registered[nextID] = (ref, action)
            } else {
                failures.append(action)
                Self.log.error("could not register \(combo.displayString, privacy: .public): \(status)")
            }
            nextID += 1
        }
        failed = failures
    }

    func unregisterAll() {
        for entry in registered.values {
            UnregisterEventHotKey(entry.ref)
        }
        registered.removeAll()
    }

    private func installHandlerIfNeeded() {
        guard handlerRef == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let callback: EventHandlerUPP = { _, event, _ in
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                           EventParamType(typeEventHotKeyID), nil,
                                           MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)
            guard status == noErr else { return status }
            HotKeyCenter.shared.fire(id: hotKeyID.id)
            return noErr
        }
        InstallEventHandler(GetApplicationEventTarget(), callback, 1, &spec, nil, &handlerRef)
    }

    private func fire(id: UInt32) {
        guard let action = registered[id]?.action else { return }
        onAction?(action)
    }
}
