import Foundation

/// Hit-testing for the round clickpad: the center selects, the ring around it
/// clicks a direction, and a drag across it swipes.
public struct ClickpadGeometry: Equatable, Sendable {
    /// Center button radius as a fraction of the pad's radius.
    public static let centerFraction: Double = 0.42
    /// Drags shorter than this count as clicks.
    public static let swipeThreshold: Double = 16

    public let diameter: Double

    public init(diameter: Double) {
        self.diameter = diameter
    }

    private var radius: Double { diameter / 2 }

    /// Command for a click at `point` (origin top-left, y grows downward),
    /// or nil when the click falls outside the pad.
    public func command(forClickAt x: Double, _ y: Double) -> RemoteCommand? {
        let dx = x - radius
        let dy = y - radius
        let distance = (dx * dx + dy * dy).squareRoot()
        guard distance <= radius else { return nil }
        if distance <= radius * Self.centerFraction { return .select }
        return Self.direction(dx: dx, dy: dy)
    }

    /// Command for a gesture from start to end: a click when it barely moved,
    /// otherwise a swipe in the dominant direction.
    public func command(from start: (x: Double, y: Double), to end: (x: Double, y: Double)) -> RemoteCommand? {
        let dx = end.x - start.x
        let dy = end.y - start.y
        if max(abs(dx), abs(dy)) < Self.swipeThreshold {
            return command(forClickAt: start.x, start.y)
        }
        return Self.direction(dx: dx, dy: dy)
    }

    private static func direction(dx: Double, dy: Double) -> RemoteCommand {
        abs(dx) > abs(dy) ? (dx > 0 ? .right : .left) : (dy > 0 ? .down : .up)
    }
}
