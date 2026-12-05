import Foundation
import XCTest
@testable import iGenticApp

final class LocalEvidenceModelPlanTests: XCTestCase {
    typealias Planner = LocalEvidenceModelPlan

    @MainActor
    func testRealExecutionAndConfirmation() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = LocalWorkspaceStore(directory: root)
        try store.apply(store.preview(name: "a", text: "Budget 42\n\nRaum Zeder"), confirmedByOwner: true)
        let plan = try await Planner.prepare(objective: "Termin vorbereiten", queries: ["Budget", "Raum Zeder"], available: { true }, propose: { objective, inputs in
            XCTAssertEqual(objective, "Termin vorbereiten")
            XCTAssertEqual(inputs, ["Budget", "Raum Zeder"])
            return [.init(queryID: 2, mode: .literal), .init(queryID: 1, mode: .allTerms)]
        }, elapsed: { 0 })
        XCTAssertEqual(plan.steps.map(\.query), ["Raum Zeder", "Budget"])
        XCTAssertThrowsError(try Planner.execute(plan, workspace: root, confirmedByOwner: false, elapsed: { XCTFail("unconfirmed execution"); return 0 }))
        let results = try Planner.execute(plan, workspace: root, confirmedByOwner: true, elapsed: { 0 })
        XCTAssertEqual(results.map(\.attemptedModes), [[.literal], [.allTerms]])
        XCTAssertTrue(results[0].report.hasSuffix("[a:3] Raum Zeder"))
        XCTAssertTrue(results[1].report.hasSuffix("[a:1] Budget 42"))
        XCTAssertEqual(try store.read(name: "a"), "Budget 42\n\nRaum Zeder")
        XCTAssertEqual(try store.listNames(), ["a"])
    }

    @MainActor
    func testRejectsMissingDuplicateOutOfRangeAndExtraSteps() async throws {
        for ids in [[], [1], [1, 1], [0, 2], [1, 3], [1, 2, 3]] {
            do {
                _ = try await Planner.prepare(objective: "Termin", queries: ["Budget", "Raum"], available: { true }, propose: { _, _ in
                    ids.map { .init(queryID: $0, mode: .adaptive) }
                }, elapsed: { 0 })
                XCTFail("invalid plan accepted")
            } catch { XCTAssertEqual(error as? Planner.Failure, .invalidProposal) }
        }
    }

    @MainActor
    func testInputAndLateProposalRejected() async throws {
        let email = ["demo", "@", "example", ".", "com"].joined()
        for queries in [["Budget", email], ["Budget", "budget"], ["Budget", "a b c d e f g h i"]] {
            do {
                _ = try await Planner.prepare(objective: "Termin", queries: queries, available: { XCTFail("invalid input"); return true }, propose: { _, _ in XCTFail("invalid input"); return [] }, elapsed: { 0 })
                XCTFail("invalid input accepted")
            } catch { }
        }
        var age: TimeInterval = 0
        do {
            _ = try await Planner.prepare(objective: "Termin", queries: ["Budget", "Raum"], available: { true }, propose: { _, _ in
                age = 60; return [.init(queryID: 1, mode: .literal), .init(queryID: 2, mode: .literal)]
            }, elapsed: { age })
            XCTFail("late proposal accepted")
        } catch { XCTAssertEqual(error as? Planner.Failure, .expired) }
        let task = Task { @MainActor in
            try await Planner.prepare(objective: "Termin", queries: ["Budget", "Raum"], available: { true }, propose: { _, _ in
                withUnsafeCurrentTask { $0?.cancel() }
                return [.init(queryID: 1, mode: .literal), .init(queryID: 2, mode: .literal)]
            }, elapsed: { 0 })
        }
        do { _ = try await task.value; XCTFail("cancelled proposal accepted") }
        catch { XCTAssertTrue(error is CancellationError) }
    }

    @MainActor
    func testFailedStepOrExpiredExecution() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = LocalWorkspaceStore(directory: root)
        try store.apply(store.preview(name: "a", text: "Budget 42"), confirmedByOwner: true)
        let plan = try await Planner.prepare(objective: "Termin", queries: ["Budget", "Raum"], available: { true }, propose: { _, _ in
            [.init(queryID: 1, mode: .literal), .init(queryID: 2, mode: .literal)]
        }, elapsed: { 0 })
        XCTAssertThrowsError(try Planner.execute(plan, workspace: root, confirmedByOwner: true, elapsed: { 0 })) {
            XCTAssertEqual($0 as? LocalEvidenceTask.Failure, .noEvidence)
        }
        var calls = 0
        XCTAssertThrowsError(try Planner.execute(plan, workspace: root, confirmedByOwner: true, elapsed: { calls += 1; return calls == 1 ? 0 : 60 })) {
            XCTAssertEqual($0 as? Planner.Failure, .expired)
        }
        XCTAssertEqual(try store.read(name: "a"), "Budget 42")
    }
}
