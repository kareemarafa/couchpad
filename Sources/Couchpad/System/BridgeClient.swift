import CouchpadCore
import Foundation
import os

/// Runs the Python helper and exchanges JSON lines with it.
/// Thread-safe: requests can come from any task; replies arrive on a pipe thread.
final class BridgeClient: @unchecked Sendable {
    private static let log = Logger(subsystem: "app.couchpad", category: "bridge")

    let pythonURL: URL
    let scriptURL: URL

    /// Called on the main queue for every helper event.
    var onEvent: ((String, JSONValue) -> Void)?
    /// Called on the main queue when the helper exits unexpectedly.
    var onExit: ((Int32) -> Void)?

    private let lock = NSLock()
    private var process: Process?
    private var input: FileHandle?
    private var outputs: [FileHandle] = []
    private var nextID = 1
    private var buffer = LineBuffer()
    private var pending: [Int: (command: String, continuation: CheckedContinuation<JSONValue, Error>)] = [:]
    private var stopping = false

    init(pythonURL: URL, scriptURL: URL) {
        self.pythonURL = pythonURL
        self.scriptURL = scriptURL
    }

    var isRunning: Bool {
        lock.withLock { process?.isRunning ?? false }
    }

    func start() throws {
        try lock.withLock {
            guard process == nil else { return }
            stopping = false
            let process = Process()
            process.executableURL = pythonURL
            process.arguments = [scriptURL.path]
            process.environment = ["PYTHONUNBUFFERED": "1", "PYTHONDONTWRITEBYTECODE": "1"]
            let stdin = Pipe(), stdout = Pipe(), stderr = Pipe()
            process.standardInput = stdin
            process.standardOutput = stdout
            process.standardError = stderr
            stdout.fileHandleForReading.readabilityHandler = { [weak self] handle in
                let data = handle.availableData
                // Empty data means end of stream; without this the handler spins forever.
                if data.isEmpty { handle.readabilityHandler = nil } else { self?.receive(data) }
            }
            stderr.fileHandleForReading.readabilityHandler = { handle in
                let data = handle.availableData
                if data.isEmpty { return handle.readabilityHandler = nil }
                Self.log.info("helper: \(String(decoding: data, as: UTF8.self), privacy: .public)")
            }
            process.terminationHandler = { [weak self] finished in
                self?.didTerminate(status: finished.terminationStatus)
            }
            try process.run()
            self.process = process
            self.input = stdin.fileHandleForWriting
            self.outputs = [stdout.fileHandleForReading, stderr.fileHandleForReading]
        }
    }

    func stop() {
        let toStop: Process? = lock.withLock {
            stopping = true
            let current = process
            try? input?.close()
            return current
        }
        toStop?.terminate()
    }

    /// Sends a request and waits for its reply.
    @discardableResult
    func request(_ cmd: String, _ args: [String: JSONValue] = [:], timeout: Double = 15) async throws -> JSONValue {
        try await withCheckedThrowingContinuation { continuation in
            // Id, registration and write happen under one lock, synchronously in
            // the caller's turn, so requests reach the helper in the order sent.
            let outcome: Result<Int, Error> = lock.withLock {
                guard let input, process?.isRunning == true else { return .failure(BridgeError.helperNotRunning) }
                let id = nextID
                nextID += 1
                do {
                    let line = try BridgeRequest(id: id, cmd: cmd, args: args).encodedLine()
                    pending[id] = (cmd, continuation)
                    try input.write(contentsOf: line)
                    return .success(id)
                } catch {
                    pending.removeValue(forKey: id)
                    return .failure(error is EncodingError ? error : BridgeError.helperNotRunning)
                }
            }
            switch outcome {
            case .failure(let error):
                continuation.resume(throwing: error)
            case .success(let id):
                DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { [weak self] in
                    self?.fail(id: id, with: BridgeError.timedOut(command: cmd))
                }
            }
        }
    }

    // MARK: - Private

    private func fail(id: Int, with error: Error) {
        let entry = lock.withLock { pending.removeValue(forKey: id) }
        entry?.continuation.resume(throwing: error)
    }

    private func receive(_ chunk: Data) {
        guard !chunk.isEmpty else { return }
        let lines = lock.withLock { buffer.append(chunk) }
        for line in lines {
            do {
                try dispatch(BridgeDecoder.decode(line: line))
            } catch {
                Self.log.error("bad helper line: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    private func dispatch(_ message: BridgeMessage) {
        switch message {
        case .reply(let id, let result):
            let entry = lock.withLock { pending.removeValue(forKey: id) }
            entry?.continuation.resume(with: result.mapError { $0 as Error })
        case .event(let name, let data):
            DispatchQueue.main.async { [weak self] in self?.onEvent?(name, data) }
        }
    }

    private func didTerminate(status: Int32) {
        let (waiting, wasStopping) = lock.withLock {
            let waiting = pending
            pending.removeAll()
            process = nil
            input = nil
            outputs.forEach { $0.readabilityHandler = nil }
            outputs = []
            buffer = LineBuffer()
            return (waiting, stopping)
        }
        for entry in waiting.values {
            entry.continuation.resume(throwing: BridgeError.helperExited(status: status))
        }
        Self.log.notice("helper exited with status \(status)")
        if !wasStopping {
            DispatchQueue.main.async { [weak self] in self?.onExit?(status) }
        }
    }
}

/// Finds the Python runtime and helper script.
enum HelperLocator {
    static var runtimeDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Couchpad/runtime", isDirectory: true)
    }

    static func python() -> URL? {
        let env = ProcessInfo.processInfo.environment["COUCHPAD_PYTHON"].map(URL.init(fileURLWithPath:))
        let candidate = env ?? runtimeDirectory.appendingPathComponent("bin/python")
        return FileManager.default.isExecutableFile(atPath: candidate.path) ? candidate : nil
    }

    static func script() -> URL? {
        if let path = ProcessInfo.processInfo.environment["COUCHPAD_HELPER"] {
            return URL(fileURLWithPath: path)
        }
        return Bundle.main.url(forResource: "couchpad_helper", withExtension: "py", subdirectory: "helper")
    }
}
