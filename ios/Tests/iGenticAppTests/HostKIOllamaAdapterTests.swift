#if os(macOS) || os(Linux)
import Foundation
import XCTest
import AgentCore
@testable import iGenticApp

final class HostKIOllamaAdapterTests: XCTestCase {
    private actor FixtureTransport {
        var requests: [Data] = []
        let response: Data
        init(response: Data) { self.response = response }
        func send(_ body: Data) -> Data { requests.append(body); return response }
        func count() -> Int { requests.count }
        func first() -> Data? { requests.first }
    }
    private static let valid = Data(#"{"model":"qwen3:4b","done":true,"response":"PONG"}"#.utf8)
    @MainActor private func setup(task: String) throws -> (HostKIExchange, UUID) {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false,
            attributes: [.posixPermissions: 0o700])
        addTeardownBlock { try FileManager.default.removeItem(at: directory) }
        let exchange = try HostKIExchange(directory: directory)
        _ = try exchange.begin(task: task)
        return (exchange, try XCTUnwrap(try exchange.status().taskID.flatMap(UUID.init(uuidString:))))
    }
    @MainActor func testSyntheticProbePersistsActualTransportResponse() async throws {
        let (exchange, id) = try setup(task: HostKIOllamaAdapter.task)
        let transport = FixtureTransport(response: Self.valid)
        let adapter = HostKIOllamaAdapter(model: .qwen3, transportAvailable: true, transport: { body in await transport.send(body) })
        let receipt = try await exchange.runOllamaProbe(taskID: id, adapter: adapter)
        XCTAssertFalse(receipt.contains("PONG"))
        XCTAssertEqual(try exchange.review().answer, "PONG")
        XCTAssertEqual(try exchange.review().id, id)
        let body = await transport.first()
        let payload = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(body)) as? [String: Any])
        XCTAssertEqual(Set(payload.keys), Set(["model", "prompt", "stream", "think", "keep_alive", "options"]))
        XCTAssertEqual(payload["prompt"] as? String, AgentLoopShortcutExchangeStore.modelPrompt(for: HostKIOllamaAdapter.task))
        XCTAssertFalse(String(decoding: try XCTUnwrap(body), as: UTF8.self).contains(id.uuidString.lowercased()))
        XCTAssertEqual(payload["model"] as? String, "qwen3:4b")
        XCTAssertEqual(payload["stream"] as? Bool, false)
        XCTAssertEqual(payload["think"] as? Bool, false)
        XCTAssertEqual(payload["keep_alive"] as? String, "0s")
        XCTAssertEqual((payload["options"] as? [String: Int])?["num_predict"], 64)
        do { _ = try await exchange.runOllamaProbe(taskID: id, adapter: adapter); XCTFail("Replay accepted") } catch {}
        let count = await transport.count(); XCTAssertEqual(count, 1)
    }
    @MainActor func testArbitraryPromptAndWrongIDNeverReachTransport() async throws {
        let (exchange, id) = try setup(task: "Andere synthetische Frage")
        let transport = FixtureTransport(response: Self.valid)
        let adapter = HostKIOllamaAdapter(model: .qwen3, transportAvailable: true, transport: { body in await transport.send(body) })
        let before = try exchange.ticket()
        do { _ = try await exchange.runOllamaProbe(taskID: id, adapter: adapter); XCTFail("Arbitrary task dispatched") } catch {}
        do { _ = try await exchange.runOllamaProbe(taskID: UUID(), adapter: adapter); XCTFail("Wrong ID dispatched") } catch {}
        do { _ = try await exchange.run(taskID: id, adapter: adapter); XCTFail("Public probe admitted as private adapter") } catch {}
        let count = await transport.count(); XCTAssertEqual(count, 0)
        XCTAssertEqual(try exchange.ticket(), before)
    }
    @MainActor func testUnconfiguredTransportAndInvalidRepliesPreserveTask() async throws {
        let (exchange, id) = try setup(task: HostKIOllamaAdapter.task)
        let before = try exchange.ticket()
        let transport = FixtureTransport(response: Self.valid)
        let disabled = HostKIOllamaAdapter(model: .qwen3, transportAvailable: false, transport: { body in await transport.send(body) })
        do { _ = try await exchange.runOllamaProbe(taskID: id, adapter: disabled); XCTFail("Unavailable transport used") } catch {}
        let count = await transport.count(); XCTAssertEqual(count, 0)
        let invalid = [Data(), Data(repeating: 65, count: 65_537),
            Data(#"{"model":"qwen3:4b","done":false,"response":"PONG"}"#.utf8),
            Data(#"{"model":"other","done":true,"response":"PONG"}"#.utf8),
            Data(#"{"model":"qwen3:4b","done":true,"response":"PONG and more"}"#.utf8),
            Data(#"{"model":"qwen3:4b","done":true,"response":"PONG","error":"failed"}"#.utf8)]
        for bytes in invalid {
            let mock = FixtureTransport(response: bytes)
            let adapter = HostKIOllamaAdapter(model: .qwen3, transportAvailable: true, transport: { body in await mock.send(body) })
            do { _ = try await exchange.runOllamaProbe(taskID: id, adapter: adapter); XCTFail("Invalid result accepted") } catch {}
            XCTAssertEqual(try exchange.ticket(), before)
        }
    }
}
#endif
