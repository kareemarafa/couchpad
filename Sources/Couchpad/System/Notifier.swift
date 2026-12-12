import CouchpadCore
import Foundation
import os
import UserNotifications

/// Posts macOS notifications for the events the user turned on.
@MainActor
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    private static let log = Logger(subsystem: "app.couchpad", category: "notifications")
    private var center: UNUserNotificationCenter { UNUserNotificationCenter.current() }

    override init() {
        super.init()
        center.delegate = self
    }

    /// Asks macOS for permission. Returns false when the user (or System Settings) said no.
    func requestPermission() async -> Bool {
        do {
            return try await center.requestAuthorization(options: [.alert, .sound])
        } catch {
            Self.log.error("permission request failed: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    func post(_ event: NotificationPreferences.Event, title: String, body: String,
              preferences: NotificationPreferences) {
        guard preferences.shouldPost(event) else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        let request = UNNotificationRequest(identifier: "\(event.rawValue)-\(UUID().uuidString)",
                                            content: content, trigger: nil)
        center.add(request) { error in
            if let error {
                Self.log.error("post failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    // Show banners even while Couchpad is the active app.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }
}
