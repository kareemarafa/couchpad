import Foundation

/// The parts of an Apple TV connection a macro needs.
public protocol MacroDriver: Sendable {
    func send(_ command: RemoteCommand) async throws
    func launchApp(bundleID: String) async throws
    func setText(_ text: String) async throws
    func currentAppBundleID() async throws -> String?
}

public enum MacroOutcome: Equatable, Sendable {
    case completed(stepsRun: Int)
    case skippedConditionNotMet
}

public struct MacroStepError: Error, LocalizedError {
    public let stepIndex: Int
    public let step: MacroStep
    public let underlying: Error

    public var errorDescription: String? {
        "Step \(stepIndex + 1) (\(step.summary)) failed: \(underlying.localizedDescription)"
    }
}

/// Runs a macro's steps in order. Sleeping is injected so tests don't wait.
public struct MacroRunner: Sendable {
    public typealias Sleeper = @Sendable (Double) async throws -> Void

    private let driver: MacroDriver
    private let sleep: Sleeper

    public init(driver: MacroDriver, sleep: @escaping Sleeper = MacroRunner.taskSleep) {
        self.driver = driver
        self.sleep = sleep
    }

    public static let taskSleep: Sleeper = { seconds in
        try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }

    public func run(_ macro: Macro) async throws -> MacroOutcome {
        if !macro.conditions.isEmpty {
            // One lookup covers every condition.
            let current = try await driver.currentAppBundleID()
            if !macro.conditions.allSatisfy({ Self.isSatisfied($0, currentApp: current) }) {
                return .skippedConditionNotMet
            }
        }
        for (index, step) in macro.steps.enumerated() {
            try Task.checkCancellation()
            do {
                try await perform(step)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                throw MacroStepError(stepIndex: index, step: step, underlying: error)
            }
        }
        return .completed(stepsRun: macro.steps.count)
    }

    static func isSatisfied(_ condition: MacroCondition, currentApp: String?) -> Bool {
        switch condition {
        case .currentAppIs(let bundleID, _): return currentApp == bundleID
        case .currentAppIsNot(let bundleID, _): return currentApp != bundleID
        }
    }

    private func perform(_ step: MacroStep) async throws {
        switch step {
        case .button(let command): try await driver.send(command)
        case .launchApp(let bundleID, _): try await driver.launchApp(bundleID: bundleID)
        case .typeText(let text): try await driver.setText(text)
        case .wait(let seconds): try await sleep(min(max(seconds, 0), MacroStep.maxWaitSeconds))
        }
    }
}
