import Foundation
import XCTest
@testable import AgentCore
@testable import iGenticApp

final class LocalMixedTextDecisionTests: XCTestCase {
    @MainActor
    func testTextProviderUsesRealReadsAndRejectsBadReply() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = LocalWorkspaceStore(directory: root)
        try store.apply(store.preview(name: "a", text: "Budget 42"), confirmedByOwner: true)
        var calls = 0
        let provider = LocalMixedReadPlan.textDecisionProvider(admitted: { true }, generate: { request in
            calls += 1
            XCTAssertFalse(request.prompt.contains("Budget 42"))
            let choice: MixedDecisionWire.Choice = calls == 1 ? .noteThenSearch : .proceed
            return .init(text: "{\"choice\":\"\(choice.rawValue)\"}", generatedTokens: 8, endedNaturally: true)
        })
        let plan = try await LocalMixedReadPlan.prepareUsingProvider(goal: "Budget", query: "Budget", note: "a", useHistory: false, history: .init(), provider: provider, elapsed: { 0 })
        let outcome = try await LocalMixedReadPlan.executeUsingProvider(plan, workspace: root, confirmedByOwner: true, provider: provider, elapsed: { 0 })
        XCTAssertEqual(outcome.receipt.completed, [.note, .search]); XCTAssertEqual(calls, 2)
        let bad = LocalMixedReadPlan.textDecisionProvider(admitted: { true }, generate: { _ in
            .init(text: "{\"choice\":\"search\",\"choice\":\"note\"}", generatedTokens: 8, endedNaturally: true)
        })
        do {
            _ = try await LocalMixedReadPlan.prepareUsingProvider(goal: "Budget", query: "Budget", note: "a", useHistory: false, history: .init(), provider: bad, elapsed: { 0 })
            XCTFail("invalid reply accepted")
        } catch { XCTAssertEqual(error as? MixedDecisionWire.Failure, .invalidReply) }
    }
}
