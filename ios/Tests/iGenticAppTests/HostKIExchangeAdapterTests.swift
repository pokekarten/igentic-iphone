#if os(macOS) || os(Linux)
import Foundation
import XCTest
import AgentCore
@testable import iGenticApp

final class HostKIExchangeAdapterTests: XCTestCase {
    @MainActor
    private final class Adapter: HostKITextAdapter {
        nonisolated let descriptor: LocalModelRuntimeDescriptor
        nonisolated let availability: LocalModelRuntimeAvailability
        var prompts: [String] = []
        let answer: @MainActor () async throws -> String

        init(kind: LocalModelExecutionKind = .local,
             availability: LocalModelRuntimeAvailability = .available,
             answer: @escaping @MainActor () async throws -> String = { "Fixture answer" }) {
            self.descriptor = .init(identifier: "fixture", modelFamily: "fixture", executionKind: kind,
                supportedCapabilities: [.textGeneration], maximumDataSensitivity: .contextualPrivateData,
                contextBudgetClass: .standard, memoryBudgetClass: .moderate)
            self.availability = availability
            self.answer = answer
        }

        func respond(to prompt: String) async throws -> String {
            prompts.append(prompt)
            return try await answer()
        }
    }

    @MainActor
    private func setup() throws -> (URL, HostKIExchange, UUID) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false,
            attributes: [.posixPermissions: 0o700])
        addTeardownBlock { try FileManager.default.removeItem(at: dir) }
        let exchange = try HostKIExchange(directory: dir)
        _ = try exchange.begin(task: "Synthetischer Auftrag")
        let id = try XCTUnwrap(try exchange.status().taskID.flatMap(UUID.init(uuidString:)))
        return (dir, exchange, id)
    }

    @MainActor
    func testOneAdapterRunReceivesOnlyPromptAndPersistsUnderOriginalID() async throws {
        let (dir, exchange, id) = try setup()
        let ticket = try JSONSerialization.jsonObject(with: Data(try exchange.ticket().utf8)) as? [String: Any]
        let adapter = Adapter()
        let receipt = try await exchange.run(taskID: id, adapter: adapter)
        XCTAssertEqual(adapter.prompts, [try XCTUnwrap(ticket?["prompt"] as? String)])
        XCTAssertFalse(adapter.prompts[0].contains(id.uuidString.lowercased()))
        XCTAssertFalse(receipt.contains("Fixture answer"))
        let state = try HostKIExchange(directory: dir).review()
        XCTAssertEqual(state.id, id)
        XCTAssertEqual(state.answer, "Fixture answer")
        do { _ = try await exchange.run(taskID: id, adapter: adapter); XCTFail("Replay accepted") }
        catch { XCTAssertEqual(adapter.prompts.count, 1) }
    }

    @MainActor
    func testWrongIDUnavailableOrDelegatedNeverDispatch() async throws {
        let (_, exchange, id) = try setup()
        let original = try exchange.ticket()
        for (requested, adapter) in [(UUID(), Adapter()),
                                     (id, Adapter(kind: .delegated)),
                                     (id, Adapter(availability: .unavailable(.notConfigured)))] {
            do { _ = try await exchange.run(taskID: requested, adapter: adapter); XCTFail("Admission bypassed") }
            catch { XCTAssertTrue(adapter.prompts.isEmpty) }
            XCTAssertEqual(try exchange.ticket(), original)
        }
    }

    @MainActor
    func testNestedRunCannotDispatchAndOwnerReplyIsNotOverwritten() async throws {
        let (dir, exchange, id) = try setup()
        let other = try HostKIExchange(directory: dir)
        let nested = Adapter()
        let adapter = Adapter {
            do { _ = try await other.run(taskID: id, adapter: nested); XCTFail("Concurrent run accepted") }
            catch { XCTAssertEqual(error as? HostKIExchange.Failure, .modelBusy) }
            _ = try other.receive(answer: "Owner reply", taskID: id.uuidString)
            return "Late model result"
        }
        do { _ = try await exchange.run(taskID: id, adapter: adapter); XCTFail("Overwrote owner reply") }
        catch { XCTAssertEqual(try other.review().answer, "Owner reply") }
        XCTAssertEqual(adapter.prompts.count, 1)
        XCTAssertTrue(nested.prompts.isEmpty)
    }

    @MainActor
    func testFailureAndInvalidOutputPreservePendingTask() async throws {
        enum Expected: Error { case failed }
        let (_, exchange, id) = try setup()
        let original = try exchange.ticket()
        for adapter in [Adapter(answer: { throw Expected.failed }), Adapter(answer: { "" }),
                        Adapter(answer: { String(repeating: "x", count: 8193) })] {
            do { _ = try await exchange.run(taskID: id, adapter: adapter); XCTFail("Accepted invalid reply") }
            catch { XCTAssertEqual(try exchange.ticket(), original) }
            XCTAssertEqual(adapter.prompts.count, 1)
        }
    }

    @MainActor
    func testCancelledResultIsNotStored() async throws {
        let (_, exchange, id) = try setup()
        let original = try exchange.ticket()
        let adapter = Adapter {
            withUnsafeCurrentTask { $0?.cancel() }
            return "Cancelled reply"
        }
        await Task { @MainActor in
            do { _ = try await exchange.run(taskID: id, adapter: adapter); XCTFail("Accepted cancelled reply") }
            catch is CancellationError {} catch { XCTFail("Unexpected error") }
        }.value
        XCTAssertEqual(adapter.prompts.count, 1)
        XCTAssertEqual(try exchange.ticket(), original)
    }
}
#endif
