import AppKit
import CouchpadCore
import SwiftUI

/// Full-screen dimmed overlay: pointer movement moves the TV selection,
/// click selects, two-finger swipes go Back/Home or change volume, Esc exits.
@MainActor
final class TrackpadOverlayController {
    private let model: AppModel
    private var window: NSWindow?
    private var observers: [NSObjectProtocol] = []

    init(model: AppModel) {
        self.model = model
    }

    func show() {
        guard window == nil, let screen = NSScreen.main else { return }
        let window = OverlayWindow(contentRect: screen.frame, styleMask: .borderless,
                                   backing: .buffered, defer: false)
        window.level = .screenSaver
        window.backgroundColor = NSColor.black.withAlphaComponent(0.72)
        window.isOpaque = false
        window.acceptsMouseMovedEvents = true
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let feedback = TrackpadFeedback()
        let view = TrackpadCaptureView(frame: screen.frame, speed: model.settings.trackpadSpeed,
                                       card: TrackpadCard(feedback: feedback))
        view.onCommands = { [weak self] commands in
            commands.forEach { self?.model.send($0) }
            if let last = commands.last { feedback.flash(last) }
        }
        view.onExit = { [weak self] in self?.hide() }
        window.contentView = view
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(view)
        // Freeze the pointer so movement only produces deltas.
        CGAssociateMouseAndMouseCursorPosition(0)
        NSCursor.hide()
        self.window = window
        // Anything that takes focus away (⌘-Tab, an alert, a Space switch, screen lock)
        // ends trackpad mode, so the pointer is never left frozen and hidden.
        let center = NotificationCenter.default
        let exit: (Notification) -> Void = { [weak self] _ in
            MainActor.assumeIsolated { self?.hide() }
        }
        observers = [
            center.addObserver(forName: NSWindow.didResignKeyNotification, object: window, queue: .main, using: exit),
            center.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main, using: exit),
            center.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil,
                               queue: .main, using: exit),
            NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main, using: exit)
        ]
    }

    func hide() {
        guard let window else { return }
        observers.forEach {
            NotificationCenter.default.removeObserver($0)
            NSWorkspace.shared.notificationCenter.removeObserver($0)
        }
        observers = []
        CGAssociateMouseAndMouseCursorPosition(1)
        NSCursor.unhide()
        window.orderOut(nil)
        self.window = nil
    }
}

private final class OverlayWindow: NSWindow {
    override var canBecomeKey: Bool { true }
}

private final class TrackpadCaptureView: NSView {
    var onCommands: (([RemoteCommand]) -> Void)?
    var onExit: (() -> Void)?
    private var gestures: TrackpadGestures

    init(frame: NSRect, speed: Double, card: TrackpadCard) {
        gestures = TrackpadGestures(speed: speed)
        super.init(frame: frame)
        let host = PassThroughHostingView(rootView: card)
        let size = host.fittingSize
        host.frame = NSRect(x: frame.width / 2 - size.width / 2, y: frame.height / 2 - size.height / 2,
                            width: size.width, height: size.height)
        host.autoresizingMask = [.minXMargin, .maxXMargin, .minYMargin, .maxYMargin]
        addSubview(host)
    }

    required init?(coder: NSCoder) { nil }

    override var acceptsFirstResponder: Bool { true }

    private func apply(_ result: (TrackpadGestures, [RemoteCommand])) {
        gestures = result.0
        if !result.1.isEmpty { onCommands?(result.1) }
    }

    override func mouseMoved(with event: NSEvent) {
        apply(gestures.movePointer(dx: event.deltaX, dy: event.deltaY))
    }

    override func mouseDragged(with event: NSEvent) {
        apply(gestures.movePointer(dx: event.deltaX, dy: event.deltaY))
    }

    override func mouseUp(with event: NSEvent) {
        onCommands?([.select])
    }

    override func rightMouseUp(with event: NSEvent) {
        onCommands?([.back])
    }

    override func scrollWheel(with event: NSEvent) {
        guard event.hasPreciseScrollingDeltas else {
            // Mouse wheel: each notch is a volume step.
            if event.scrollingDeltaY != 0 { onCommands?([event.scrollingDeltaY > 0 ? .volumeUp : .volumeDown]) }
            return
        }
        if event.momentumPhase != [] { return }
        // With natural scrolling the deltas follow the fingers in screen space
        // (y grows downward); otherwise both axes are reversed.
        let sign: Double = event.isDirectionInvertedFromDevice ? 1 : -1
        apply(gestures.scroll(fingerDX: sign * event.scrollingDeltaX, fingerDY: -sign * event.scrollingDeltaY))
        if event.phase.contains(.ended) || event.phase.contains(.cancelled) {
            apply(gestures.endScroll())
        }
    }

    override func keyDown(with event: NSEvent) {
        switch Int(event.keyCode) {
        case Int(KeyCombo.Key.escape): onExit?()
        case Int(KeyCombo.Key.returnKey), Int(KeyCombo.Key.space): onCommands?([.select])
        case Int(KeyCombo.Key.leftArrow): onCommands?([.left])
        case Int(KeyCombo.Key.rightArrow): onCommands?([.right])
        case Int(KeyCombo.Key.upArrow): onCommands?([.up])
        case Int(KeyCombo.Key.downArrow): onCommands?([.down])
        case Int(KeyCombo.Key.delete): onCommands?([.back])
        default: super.keyDown(with: event)
        }
    }
}

/// Draws the card but lets every click and scroll reach the capture view.
private final class PassThroughHostingView<Content: View>: NSHostingView<Content> {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
