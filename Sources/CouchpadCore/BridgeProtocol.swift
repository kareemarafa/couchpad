import Foundation

/// One request line sent to the Python helper on stdin.
public struct BridgeRequest: Codable, Equatable, Sendable {
    public let id: Int
    public let cmd: String
    public let args: [String: JSONValue]

    public init(id: Int, cmd: String, args: [String: JSONValue] = [:]) {
        self.id = id
        self.cmd = cmd
        self.args = args
    }

    public func encodedLine() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        var data = try encoder.encode(self)
        data.append(0x0A)
        return data
    }
}

/// One line read from the helper's stdout: a reply to a request, or an event.
public enum BridgeMessage: Equatable, Sendable {
    case reply(id: Int, result: Result<JSONValue, BridgeError>)
    case event(name: String, data: JSONValue)
}

public enum BridgeError: Error, Equatable, LocalizedError, Sendable {
    case remote(code: String, message: String)
    case malformed(String)
    case helperNotRunning
    case helperExited(status: Int32)
    case timedOut(command: String)

    public var errorDescription: String? {
        switch self {
        case .remote(_, let message): return message
        case .malformed(let detail): return "The helper sent an unreadable reply (\(detail))."
        case .helperNotRunning: return "The Apple TV helper isn't running."
        case .helperExited(let status): return "The Apple TV helper stopped (exit \(status))."
        case .timedOut(let command): return "The Apple TV didn't answer in time (\(command))."
        }
    }

    public var code: String? {
        if case .remote(let code, _) = self { return code }
        return nil
    }
}

public enum BridgeDecoder {
    private struct Wire: Decodable {
        let id: Int?
        let ok: Bool?
        let result: JSONValue?
        let error: WireError?
        let event: String?
        let data: JSONValue?
    }

    private struct WireError: Decodable {
        let code: String
        let message: String
    }

    public static func decode(line: Data) throws -> BridgeMessage {
        let wire: Wire
        do {
            wire = try JSONDecoder().decode(Wire.self, from: line)
        } catch {
            throw BridgeError.malformed(String(decoding: line.prefix(120), as: UTF8.self))
        }
        if let event = wire.event {
            return .event(name: event, data: wire.data ?? .null)
        }
        guard let id = wire.id, let ok = wire.ok else {
            throw BridgeError.malformed("missing id/ok")
        }
        if ok {
            return .reply(id: id, result: .success(wire.result ?? .null))
        }
        let error = wire.error ?? WireError(code: "unknown", message: "Unknown helper error")
        return .reply(id: id, result: .failure(.remote(code: error.code, message: error.message)))
    }
}

/// Splits a byte stream into newline-terminated lines, keeping the remainder.
public struct LineBuffer: Sendable {
    public private(set) var pending = Data()

    public init() {}

    public mutating func append(_ chunk: Data) -> [Data] {
        pending.append(chunk)
        var lines: [Data] = []
        while let newline = pending.firstIndex(of: 0x0A) {
            let line = pending[pending.startIndex..<newline]
            if !line.isEmpty { lines.append(Data(line)) }
            pending = Data(pending[pending.index(after: newline)...])
        }
        return lines
    }
}
