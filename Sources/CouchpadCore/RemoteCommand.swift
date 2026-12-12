import Foundation

/// Every button-style action the Apple TV understands.
/// The raw value is the command name the Python helper expects.
public enum RemoteCommand: String, Codable, CaseIterable, Sendable, Identifiable {
    case up, down, left, right, select
    case back, home, controlCenter, appSwitcher
    case playPause, previous, next, skipBackward, skipForward
    case volumeUp, volumeDown, mute
    case wake, sleep, screensaver, tvSettings, channelUp, channelDown

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .up: return "Up"
        case .down: return "Down"
        case .left: return "Left"
        case .right: return "Right"
        case .select: return "Select"
        case .back: return "Back"
        case .home: return "Home"
        case .controlCenter: return "Control Center"
        case .appSwitcher: return "App Switcher"
        case .playPause: return "Play/Pause"
        case .previous: return "Previous"
        case .next: return "Next"
        case .skipBackward: return "Skip Back"
        case .skipForward: return "Skip Forward"
        case .volumeUp: return "Volume Up"
        case .volumeDown: return "Volume Down"
        case .mute: return "Mute"
        case .wake: return "Wake / Turn On"
        case .sleep: return "Sleep"
        case .screensaver: return "Screensaver"
        case .tvSettings: return "Apple TV Settings"
        case .channelUp: return "Channel Up"
        case .channelDown: return "Channel Down"
        }
    }

    /// SF Symbol shown on buttons and in lists.
    public var symbol: String {
        switch self {
        case .up: return "chevron.up"
        case .down: return "chevron.down"
        case .left: return "chevron.left"
        case .right: return "chevron.right"
        case .select: return "circle.fill"
        case .back: return "chevron.backward"
        case .home: return "tv"
        case .controlCenter: return "square.grid.3x3"
        case .appSwitcher: return "square.on.square"
        case .playPause: return "playpause.fill"
        case .previous: return "backward.end.fill"
        case .next: return "forward.end.fill"
        case .skipBackward: return "gobackward"
        case .skipForward: return "goforward"
        case .volumeUp: return "speaker.wave.3.fill"
        case .volumeDown: return "speaker.wave.1.fill"
        case .mute: return "speaker.slash.fill"
        case .wake: return "power"
        case .sleep: return "moon.fill"
        case .screensaver: return "photo.stack"
        case .tvSettings: return "gearshape"
        case .channelUp: return "arrow.up.square"
        case .channelDown: return "arrow.down.square"
        }
    }
}
