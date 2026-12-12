import Foundation
import os
import ServiceManagement

/// Turns "Open at Login" on when the app is started with `--enable-open-at-login`
/// (the same switch as in Settings, for setting it up without the UI).
enum LoginItem {
    static let enableArgument = "--enable-open-at-login"
    private static let log = Logger(subsystem: "app.couchpad", category: "login")

    static func applyLaunchArguments(_ arguments: [String] = CommandLine.arguments) {
        guard arguments.contains(enableArgument) else { return }
        do {
            try SMAppService.mainApp.register()
        } catch {
            log.error("couldn't turn on Open at Login: \(error.localizedDescription, privacy: .public)")
        }
        log.notice("Open at Login status: \(describe(SMAppService.mainApp.status), privacy: .public)")
    }

    private static func describe(_ status: SMAppService.Status) -> String {
        switch status {
        case .enabled: return "enabled"
        case .requiresApproval: return "requires approval in System Settings"
        case .notRegistered: return "not registered"
        case .notFound: return "not found"
        @unknown default: return "unknown"
        }
    }
}
