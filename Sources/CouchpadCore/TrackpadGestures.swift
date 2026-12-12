import Foundation

/// Turns raw pointer and scroll deltas into remote commands for trackpad mode.
/// Value type: each input returns the new state plus any commands to send.
public struct TrackpadGestures: Equatable, Sendable {
    /// Points of pointer travel per arrow press at speed 1.0.
    public static let baseStepDistance: Double = 60
    /// Points of two-finger travel before a swipe counts.
    public static let swipeDistance: Double = 50
    /// Points of vertical two-finger travel per volume step.
    public static let volumeStepDistance: Double = 30

    public let speed: Double
    public let pointerX: Double
    public let pointerY: Double
    public let scrollX: Double
    public let scrollY: Double
    /// Set once a two-finger gesture has committed to an axis.
    public let scrollAxis: Axis?

    public enum Axis: Equatable, Sendable { case horizontal, vertical }

    public init(speed: Double) {
        self.init(speed: speed, pointerX: 0, pointerY: 0, scrollX: 0, scrollY: 0, scrollAxis: nil)
    }

    private init(speed: Double, pointerX: Double, pointerY: Double,
                 scrollX: Double, scrollY: Double, scrollAxis: Axis?) {
        self.speed = min(max(speed, 0.25), 4)
        self.pointerX = pointerX
        self.pointerY = pointerY
        self.scrollX = scrollX
        self.scrollY = scrollY
        self.scrollAxis = scrollAxis
    }

    private var stepDistance: Double { Self.baseStepDistance / speed }

    /// Pointer movement (screen points, y grows downward). Emits one arrow per step.
    public func movePointer(dx: Double, dy: Double) -> (TrackpadGestures, [RemoteCommand]) {
        var x = pointerX + dx
        var y = pointerY + dy
        var commands: [RemoteCommand] = []
        let step = stepDistance
        // Only the dominant axis moves the selection; the other decays to avoid diagonal drift.
        if abs(x) >= abs(y) {
            while abs(x) >= step {
                commands.append(x > 0 ? .right : .left)
                x -= x > 0 ? step : -step
            }
            y *= 0.5
        } else {
            while abs(y) >= step {
                commands.append(y > 0 ? .down : .up)
                y -= y > 0 ? step : -step
            }
            x *= 0.5
        }
        return (copy(pointerX: x, pointerY: y), commands)
    }

    /// Two-finger scroll deltas in finger direction (positive x = fingers moved right,
    /// positive y = fingers moved up). Vertical emits volume steps as it goes;
    /// horizontal waits for `endScroll`.
    public func scroll(fingerDX: Double, fingerDY: Double) -> (TrackpadGestures, [RemoteCommand]) {
        let x = scrollX + fingerDX
        var y = scrollY + fingerDY
        let axis = scrollAxis ?? Self.decideAxis(x: x, y: y)
        guard axis == .vertical else {
            return (copy(scrollX: x, scrollY: y, scrollAxis: axis), [])
        }
        var commands: [RemoteCommand] = []
        while abs(y) >= Self.volumeStepDistance {
            commands.append(y > 0 ? .volumeUp : .volumeDown)
            y -= y > 0 ? Self.volumeStepDistance : -Self.volumeStepDistance
        }
        return (copy(scrollX: x, scrollY: y, scrollAxis: axis), commands)
    }

    /// Gesture ended: a horizontal swipe becomes Back (right) or Home (left).
    public func endScroll() -> (TrackpadGestures, [RemoteCommand]) {
        let reset = copy(scrollX: 0, scrollY: 0, scrollAxis: .some(nil))
        guard scrollAxis == .horizontal, abs(scrollX) >= Self.swipeDistance else { return (reset, []) }
        return (reset, [scrollX > 0 ? .back : .home])
    }

    private static func decideAxis(x: Double, y: Double) -> Axis? {
        let threshold = 8.0
        guard max(abs(x), abs(y)) >= threshold else { return nil }
        return abs(x) > abs(y) ? .horizontal : .vertical
    }

    private func copy(pointerX: Double? = nil, pointerY: Double? = nil, scrollX: Double? = nil,
                      scrollY: Double? = nil, scrollAxis: Axis?? = nil) -> TrackpadGestures {
        TrackpadGestures(
            speed: speed,
            pointerX: pointerX ?? self.pointerX,
            pointerY: pointerY ?? self.pointerY,
            scrollX: scrollX ?? self.scrollX,
            scrollY: scrollY ?? self.scrollY,
            scrollAxis: scrollAxis ?? self.scrollAxis
        )
    }
}

/// Delay schedule for reconnecting after the Apple TV drops off.
public struct ReconnectPolicy: Sendable {
    public let initial: Double
    public let maximum: Double

    public init(initial: Double = 2, maximum: Double = 30) {
        self.initial = initial
        self.maximum = maximum
    }

    public func delay(forAttempt attempt: Int) -> Double {
        let exponent = Double(max(attempt, 0))
        return min(initial * pow(2, exponent), maximum)
    }
}
