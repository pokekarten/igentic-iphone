import Foundation
import XCTest
@testable import iGenticApp

final class LocalEvidenceGoalPlanTests: XCTestCase {
    typealias Planner = LocalEvidenceModelPlan

    @MainActor
    func testOneGoalProducesReviewedRealMultiSearch() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let plan = try await Planner.prepareGoal(objective: "Finde Budget und Raum Zeder", available: { true }, propose: { words in
            XCTAssertEqual(words, ["Finde", "Budget", "und", "Raum", "Zeder"])
            XCTAssertFalse(FileManager.default.fileExists(atPath: root.path))
            return [.init(firstWord: 4, lastWord: 5, mode: .adaptive), .init(firstWord: 2, lastWord: 2, mode: .literal)]
        }, elapsed: { 0 })
        XCTAssertEqual(plan.steps.map(\.query), ["Raum Zeder", "Budget"])
        XCTAssertThrowsError(try Planner.execute(plan, workspace: root, confirmedByOwner: false, elapsed: { XCTFail("unconfirmed"); return 0 }))
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.path))
        let store = LocalWorkspaceStore(directory: root)
        try store.apply(store.preview(name: "a", text: "Budget 42\nRaum Nord\nZeder"), confirmedByOwner: true)
        let results = try Planner.execute(plan, workspace: root, confirmedByOwner: true, elapsed: { 0 })
        XCTAssertEqual(results.map(\.attemptedModes), [[.literal, .allTerms], [.literal]])
        XCTAssertTrue(results[0].report.hasSuffix("[a:2] Raum Nord\n[a:3] Zeder"))
        XCTAssertTrue(results[1].report.hasSuffix("[a:1] Budget 42"))
        XCTAssertEqual(try store.read(name: "a"), "Budget 42\nRaum Nord\nZeder")
        XCTAssertEqual(try store.listNames(), ["a"])
    }

    @MainActor
    func testMalformedSpansAreRejected() async throws {
        let p: (Int, Int) -> Planner.GoalProposal = { .init(firstWord: $0, lastWord: $1, mode: .literal) }
        for proposals in [[], [p(0, 1)], [p(2, 1)], [p(1, Int.max)], [p(1, 9)], [p(1, 2), p(2, 3)], [p(1, 1), p(1, 1)], [p(1, 1), p(2, 2), p(3, 3), p(4, 4)], [p(1, 1), p(9, 9)]] {
            do {
                _ = try await Planner.prepareGoal(objective: "Budget a b c d e f g budget", available: { true }, propose: { _ in proposals }, elapsed: { 0 })
                XCTFail("invalid plan accepted")
            } catch { XCTAssertEqual(error as? Planner.Failure, .invalidProposal) }
        }
    }

    @MainActor
    func testInvalidGoalAndUnavailableModelNeverInvokeProvider() async throws {
        let email = ["demo", "@", "example", ".", "com"].joined()
        for goal in [" ", "!!!", email, Array(repeating: "a", count: 41).joined(separator: " "), "a\nb"] {
            do {
                _ = try await Planner.prepareGoal(objective: goal, available: { XCTFail("invalid goal"); return true }, propose: { _ in XCTFail("invalid goal"); return [] }, elapsed: { 0 })
                XCTFail("invalid goal accepted")
            } catch { XCTAssertEqual(error as? Planner.Failure, .invalidInput) }
        }
        do {
            _ = try await Planner.prepareGoal(objective: "Budget", available: { false }, propose: { _ in XCTFail("unavailable provider"); return [] }, elapsed: { 0 })
            XCTFail("unavailable provider accepted")
        } catch { XCTAssertEqual(error as? Planner.Failure, .modelUnavailable) }
    }

    @MainActor
    func testSingleSpanUnicodeAndLateOrCancelledProposal() async throws {
        let plan = try await Planner.prepareGoal(objective: "Finde München!", available: { true }, propose: { words in
            XCTAssertEqual(words, ["Finde", "München"])
            return [.init(firstWord: 2, lastWord: 2, mode: .adaptive)]
        }, elapsed: { 0 })
        XCTAssertEqual(plan.steps.map(\.query), ["München"])
        var age: TimeInterval = 0
        do {
            _ = try await Planner.prepareGoal(objective: "Budget", available: { true }, propose: { _ in
                age = 60; return [.init(firstWord: 1, lastWord: 1, mode: .literal)]
            }, elapsed: { age })
            XCTFail("late plan accepted")
        } catch { XCTAssertEqual(error as? Planner.Failure, .expired) }
        let task = Task { @MainActor in
            try await Planner.prepareGoal(objective: "Budget", available: { true }, propose: { _ in
                withUnsafeCurrentTask { $0?.cancel() }
                return [.init(firstWord: 1, lastWord: 1, mode: .literal)]
            }, elapsed: { 0 })
        }
        do { _ = try await task.value; XCTFail("cancelled proposal accepted") }
        catch { XCTAssertTrue(error is CancellationError) }
    }
}
