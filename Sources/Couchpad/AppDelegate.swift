import AppKit
import Combine
import CouchpadCore
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private let model = AppModel()
    private var statusItem: NSStatusItem?
    private let popover = NSPopover()
    private var settingsWindow: NSWindow?
    private lazy var trackpad = TrackpadOverlayController(model: model)
    private var pairingWatch: AnyCancellable?

    func applicationDidFinishLaunching(_ notification: Notification) {
        LoginItem.applyLaunchArguments()
        setUpStatusItem()
        setUpPopover()
        model.onShortcutsChanged = { [weak self] in self?.applyShortcuts() }
        model.onTrackpadRequested = { [weak self] in self?.startTrackpad() }
        model.onPreferencesChanged = { [weak self] in self?.applyPopoverBehavior() }
        applyShortcuts()
        // `--show-remote`: open the remote right away (handy for screenshots and demos).
        if CommandLine.arguments.contains("--show-remote") {
            // Stays open until the icon is clicked: an app opened in the background isn't
            // active, so a transient popover would close straight away.
            popover.behavior = .applicationDefined
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.showPopover() }
        }
        // Pairing happens in the popover, even when started from Settings.
        pairingWatch = model.$pairing
            .map { $0 != nil }
            .removeDuplicates()
            .filter { $0 }
            .sink { [weak self] _ in
                guard let self, !self.popover.isShown else { return }
                self.settingsWindow?.orderOut(nil)
                self.showPopover()
            }
        model.start()
        if model.device == nil || model.setupProblem != nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.showPopover() }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        trackpad.hide()
        HotKeyCenter.shared.unregisterAll()
        model.shutdown()
    }

    // MARK: Status item

    private func setUpStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            button.image = NSImage(systemSymbolName: "tv", accessibilityDescription: "Couchpad")
            button.target = self
            button.action = #selector(statusItemClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        statusItem = item
    }

    @objc private func statusItemClicked(_ sender: NSStatusBarButton) {
        if NSApp.currentEvent?.type == .rightMouseUp {
            showContextMenu()
        } else if popover.isShown {
            popover.performClose(sender)
        } else {
            showPopover()
        }
    }

    private func showContextMenu() {
        let menu = NSMenu()
        menu.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",").target = self
        menu.addItem(withTitle: "Trackpad Mode", action: #selector(startTrackpadFromMenu), keyEquivalent: "").target = self
        let shortcuts = menu.addItem(withTitle: "Use Global Shortcuts", action: #selector(toggleShortcuts),
                                     keyEquivalent: "")
        shortcuts.target = self
        shortcuts.state = model.settings.shortcutsEnabled ? .on : .off
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Couchpad", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        statusItem?.menu = menu
        statusItem?.button?.performClick(nil)
        statusItem?.menu = nil
    }

    // MARK: Popover

    private func setUpPopover() {
        applyPopoverBehavior()
        popover.animates = true
        popover.delegate = self
        let root = RootView(
            openShortcutSettings: { [weak self] in self?.openShortcutSettings() },
            startTrackpad: { [weak self] in self?.startTrackpad() }
        ).environmentObject(model)
        popover.contentViewController = NSHostingController(rootView: root)
    }

    /// "Hide Automatically": close on an outside click, or stay until the icon is clicked again.
    private func applyPopoverBehavior() {
        popover.behavior = model.preferences.hideAutomatically ? .transient : .applicationDefined
    }

    /// Back to the user's "Hide Automatically" choice after a `--show-remote` launch.
    func popoverDidClose(_ notification: Notification) {
        applyPopoverBehavior()
    }

    func showPopover() {
        guard let button = statusItem?.button else { return }
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    // MARK: Settings window

    /// Menu bar "Settings…": open the remote on its Settings page.
    @objc func openSettings() {
        model.route = .settings
        if !popover.isShown { showPopover() }
    }

    func openShortcutSettings() {
        popover.performClose(nil)
        if settingsWindow == nil {
            let controller = NSHostingController(rootView: SettingsView().environmentObject(model))
            let window = NSWindow(contentViewController: controller)
            window.title = "Keyboard Shortcuts"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    // MARK: Shortcuts and trackpad

    private func applyShortcuts() {
        guard model.settings.shortcutsEnabled else { return HotKeyCenter.shared.unregisterAll() }
        HotKeyCenter.shared.activate(model.settings.shortcuts) { [weak self] action in
            self?.model.perform(action)
        }
    }

    @objc private func startTrackpadFromMenu() { startTrackpad() }

    @objc private func toggleShortcuts() {
        model.setShortcutsEnabled(!model.settings.shortcutsEnabled)
    }

    private func startTrackpad() {
        popover.performClose(nil)
        guard model.isConnected else { return model.show("Connect to your Apple TV first.", isError: true) }
        trackpad.show()
    }
}
