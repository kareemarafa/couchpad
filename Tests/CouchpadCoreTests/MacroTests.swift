import Foundation
import Testing
@testable import CouchpadCore

/// Records what a macro asked the Apple TV to do.
actor FakeDriver: MacroDriver {
    enum Call: Equatable {
        case send(RemoteCommand)
        case launch(String)
        case text(String)
    }

    private(set) var calls: [Call] = []
    private let currentApp: String?
    private let failOn: RemoteCommand?

    init(currentApp: String? = nil, failOn: RemoteCommand? = nil) {
        self.currentApp = currentApp
        self.failOn = failOn
    }

    struct Boom: Error {}

    func send(_ command: RemoteCommand) async throws {
        if command == failOn { throw Boom() }
        calls.append(.send(command))
    }

    func launchApp(bundleID: String) async throws { calls.append(.launch(bundleID)) }
    func setText(_ text: String) async throws { calls.append(.text(text)) }
    func currentAppBundleID() async throws -> String? { currentApp }
}

actor SleepLog {
    private(set) var waits: [Double] = []
    func record(_ seconds: Double) { waits.append(seconds) }
}

struct MacroRunnerTests {
    private let movieNight = Macro(name: "Movie Night", steps: [
        .button(.wake), .wait(seconds: 2), .launchApp(bundleID: "com.plexapp.plex", name: "Plex"),
        .typeText("dune"), .button(.volumeUp)
    ])

    @Test("Steps run in order and waits go through the injected sleeper")
    func runsInOrder() async throws {
        let driver = FakeDriver()
        let log = SleepLog()
        let runner = MacroRunner(driver: driver) { await log.record($0) }

        let outcome = try await runner.run(movieNight)

        #expect(outcome == .completed(stepsRun: 5))
        #expect(await driver.calls == [
            .send(.wake), .launch("com.plexapp.plex"), .text("dune"), .send(.volumeUp)
        ])
        #expect(await log.waits == [2])
    }

    @Test("A macro whose condition fails runs nothing")
    func conditionNotMet() async throws {
        let driver = FakeDriver(currentApp: "com.apple.TVWatchList")
        let macro = Macro(name: "Skip Intro",
                          conditions: [.currentAppIs(bundleID: "com.netflix.Netflix", name: "Netflix")],
                          steps: [.button(.select)])
        let outcome = try await MacroRunner(driver: driver) { _ in }.run(macro)
        #expect(outcome == .skippedConditionNotMet)
        #expect(await driver.calls.isEmpty)
    }

    @Test("A macro whose condition holds runs")
    func conditionMet() async throws {
        let driver = FakeDriver(currentApp: "com.netflix.Netflix")
        let macro = Macro(name: "Skip Intro",
                          conditions: [.currentAppIs(bundleID: "com.netflix.Netflix", name: "Netflix")],
                          steps: [.button(.select)])
        let outcome = try await MacroRunner(driver: driver) { _ in }.run(macro)
        #expect(outcome == .completed(stepsRun: 1))
        #expect(await driver.calls == [.send(.select)])
    }

    @Test("A failing step stops the macro and names the step")
    func failureStops() async throws {
        let driver = FakeDriver(failOn: .wake)
        do {
            _ = try await MacroRunner(driver: driver) { _ in }.run(movieNight)
            Issue.record("expected failure")
        } catch let error as MacroStepError {
            #expect(error.stepIndex == 0)
            #expect(error.errorDescription?.contains("Wake") == true)
        }
        #expect(await driver.calls.isEmpty)
    }

    @Test("Waits are clamped to the maximum")
    func waitClamped() async throws {
        let log = SleepLog()
        let macro = Macro(name: "Long", steps: [.wait(seconds: 500)])
        _ = try await MacroRunner(driver: FakeDriver()) { await log.record($0) }.run(macro)
        #expect(await log.waits == [MacroStep.maxWaitSeconds])
    }
}

struct MacroModelTests {
    @Test("Validation catches empty names, no steps, bad waits and empty text")
    func validation() {
        #expect(throws: Macro.ValidationError.emptyName) {
            try Macro(name: "  ", steps: [.button(.home)]).validate()
        }
        #expect(throws: Macro.ValidationError.noSteps) {
            try Macro(name: "x", steps: []).validate()
        }
        #expect(throws: Macro.ValidationError.invalidWait(index: 1)) {
            try Macro(name: "x", steps: [.button(.home), .wait(seconds: 0)]).validate()
        }
        #expect(throws: Macro.ValidationError.emptyText(index: 0)) {
            try Macro(name: "x", steps: [.typeText("")]).validate()
        }
        #expect(throws: Never.self) { try Macro.examples.forEach { try $0.validate() } }
    }

    @Test("Step list edits return new arrays and ignore out-of-range indexes")
    func stepListEdits() {
        let steps: [MacroStep] = [.button(.up), .button(.down), .button(.left)]
        #expect(StepList.moving(steps, from: 0, by: 1) == [.button(.down), .button(.up), .button(.left)])
        #expect(StepList.moving(steps, from: 0, by: -1) == steps)
        #expect(StepList.removing(steps, at: 1) == [.button(.up), .button(.left)])
        #expect(StepList.removing(steps, at: 9) == steps)
        #expect(StepList.replacing(steps, at: 2, with: .button(.home)) == [.button(.up), .button(.down), .button(.home)])
    }

    @Test("with(conditions:) replaces conditions; other edits keep them")
    func clearCondition() {
        let macro = Macro.examples[1]
        #expect(!macro.conditions.isEmpty)
        #expect(macro.with(conditions: []).conditions.isEmpty)
        #expect(macro.with(name: "Renamed").conditions == macro.conditions)
    }

    @Test("All conditions must hold, including 'is not'", arguments: [
        ("com.netflix.Netflix", true), ("com.plexapp.plex", false), ("com.apple.TVWatchList", false)
    ])
    func allConditions(currentApp: String, runs: Bool) async throws {
        let driver = FakeDriver(currentApp: currentApp)
        let macro = Macro(name: "Mixed", conditions: [
            .currentAppIsNot(bundleID: "com.plexapp.plex", name: "Plex"),
            .currentAppIs(bundleID: "com.netflix.Netflix", name: "Netflix")
        ], steps: [.button(.select)])
        let outcome = try await MacroRunner(driver: driver) { _ in }.run(macro)
        #expect((outcome == .completed(stepsRun: 1)) == runs)
    }

    @Test("A macro saved with the old single condition still loads")
    func legacyCondition() throws {
        // Shape written by earlier versions (copied from a real saved macro).
        let json = #"{"steps":[{"button":{"_0":"select"}}],"id":"00000000-0000-4000-8000-000000000001","condition":{"currentAppIs":{"name":"Netflix","bundleID":"com.netflix.Netflix"}},"name":"Skip Intro"}"#
        let macro = try JSONDecoder().decode(Macro.self, from: Data(json.utf8))
        #expect(macro.conditions == [.currentAppIs(bundleID: "com.netflix.Netflix", name: "Netflix")])
        #expect(macro.steps == [.button(.select)])
        #expect(macro.symbol == nil)

        let plain = #"{"steps":[],"id":"00000000-0000-4000-8000-000000000001","name":"x"}"#
        #expect(try JSONDecoder().decode(Macro.self, from: Data(plain.utf8)).conditions.isEmpty)
    }

    @Test("Macros round-trip through JSON")
    func roundTrip() throws {
        let macro = Macro.examples[0].with(symbol: .some("star.fill"))
        let decoded = try JSONDecoder().decode(Macro.self, from: JSONEncoder().encode(macro))
        #expect(decoded == macro)
    }

    @Test("Icons come from the name unless one was picked")
    func symbols() {
        #expect(Macro(name: "Good Night", steps: []).displaySymbol == "moon.zzz.fill")
        #expect(Macro(name: "Whatever", steps: []).displaySymbol == "bolt.fill")
        #expect(Macro(name: "Good Night", steps: [], symbol: "star.fill").displaySymbol == "star.fill")
    }

    @Test("Step summaries read naturally")
    func summaries() {
        #expect(MacroStep.wait(seconds: 2).summary == "Wait 2s")
        #expect(MacroStep.wait(seconds: 1.5).summary == "Wait 1.5s")
        #expect(MacroStep.launchApp(bundleID: "a", name: "Plex").summary == "Launch Plex")
    }
}
