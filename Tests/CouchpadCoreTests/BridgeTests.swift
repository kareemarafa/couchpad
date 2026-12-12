import Foundation
import Testing
@testable import CouchpadCore

struct BridgeTests {
    private func line(_ text: String) -> Data { Data(text.utf8) }

    @Test("Requests encode as one sorted JSON line")
    func requestEncoding() throws {
        let request = BridgeRequest(id: 7, cmd: "launch", args: ["bundle_id": "com.netflix.Netflix"])
        let text = String(decoding: try request.encodedLine(), as: UTF8.self)
        #expect(text == #"{"args":{"bundle_id":"com.netflix.Netflix"},"cmd":"launch","id":7}"# + "\n")
    }

    @Test("Successful replies decode with their result")
    func successReply() throws {
        let message = try BridgeDecoder.decode(line: line(#"{"id":3,"ok":true,"result":{"name":"Living Room"}}"#))
        #expect(message == .reply(id: 3, result: .success(["name": "Living Room"])))
    }

    @Test("Error replies carry the helper's code and message")
    func errorReply() throws {
        let message = try BridgeDecoder.decode(
            line: line(#"{"id":4,"ok":false,"error":{"code":"not_connected","message":"No Apple TV"}}"#))
        #expect(message == .reply(id: 4, result: .failure(.remote(code: "not_connected", message: "No Apple TV"))))
    }

    @Test("Events decode without an id")
    func event() throws {
        let message = try BridgeDecoder.decode(line: line(#"{"event":"connection_lost","data":{"reason":"timeout"}}"#))
        #expect(message == .event(name: "connection_lost", data: ["reason": "timeout"]))
    }

    @Test("Garbage and half messages are reported as malformed", arguments: [
        "not json", #"{"ok":true}"#, #"{"id":1}"#
    ])
    func malformed(text: String) {
        #expect(throws: BridgeError.self) { try BridgeDecoder.decode(line: line(text)) }
    }

    @Test("Line buffer splits chunks and keeps partial lines")
    func lineBuffer() {
        var buffer = LineBuffer()
        #expect(buffer.append(line("{\"a\":1}\n{\"b\"")) == [line("{\"a\":1}")])
        #expect(buffer.append(line(":2}\n\n")) == [line("{\"b\":2}")])
        #expect(buffer.pending.isEmpty)
    }

    @Test("Discovered devices parse from helper JSON")
    func deviceParsing() {
        let json: JSONValue = [
            "id": "ABC", "name": "Living Room", "address": "192.168.1.20",
            "model": "AppleTV4KGen3", "is_apple_tv": true, "airplay_id": "AA:BB", "mac": .null
        ]
        let device = DiscoveredDevice(json: json)
        #expect(device?.name == "Living Room")
        #expect(device?.isAppleTV == true)
        #expect(device?.mac == nil)
        #expect(DiscoveredDevice(json: ["name": "no id"]) == nil)
    }
}
