import Testing
@testable import CouchpadCore

struct ClickpadTests {
    private let pad = ClickpadGeometry(diameter: 200)

    @Test("Clicks hit the center or the ring direction", arguments: [
        (100.0, 100.0, RemoteCommand.select),
        (100.0, 130.0, .select),
        (100.0, 10.0, .up),
        (100.0, 190.0, .down),
        (10.0, 100.0, .left),
        (190.0, 100.0, .right),
        (160.0, 40.0, .up)  // diagonal leans to the larger axis (dy = -60 vs dx = 60 → vertical on tie)
    ])
    func clicks(x: Double, y: Double, expected: RemoteCommand) {
        #expect(pad.command(forClickAt: x, y) == expected)
    }

    @Test("Clicks outside the circle do nothing")
    func outside() {
        #expect(pad.command(forClickAt: 5, 5) == nil)
        #expect(pad.command(forClickAt: 199, 199) == nil)
    }

    @Test("Short drags are clicks at the start point; longer drags swipe")
    func drags() {
        #expect(pad.command(from: (100, 100), to: (108, 104)) == .select)
        #expect(pad.command(from: (100, 100), to: (160, 110)) == .right)
        #expect(pad.command(from: (100, 100), to: (90, 30)) == .up)
        #expect(pad.command(from: (20, 100), to: (20, 170)) == .down)
    }
}
