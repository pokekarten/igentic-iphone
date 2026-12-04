import Foundation
import XCTest
@testable import iGenticApp

final class LocalMixedAdaptiveTests: XCTestCase {
    typealias Planner = LocalMixedReadPlan

    @MainActor
    func testEarlyFinishUsesRealMetadataAndSkipsMissingSecondNote() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = LocalWorkspaceStore(directory: root)
        try store.apply(store.preview(name: "a", text: "Budget 42\nRaum Zeder"), confirmedByOwner: true)
        let plan = try await Planner.prepare(goal: "Budget", query: "Budget", note: "absent", available: { true }, propose: { _, _, _ in [.search, .note] }, elapsed: { 0 })
        let result = try await Planner.executeAdaptive(plan, workspace: root, confirmedByOwner: true, available: { true }, decide: { goal, observation, next in
            XCTAssertEqual(goal, "Budget")
            XCTAssertEqual(observation, .init(operation: .search, included: 1, total: 1))
            XCTAssertEqual(next, .note)
            return .finish
        }, elapsed: { 0 })
        XCTAssertEqual(result.skipped, .note)
        XCTAssertEqual(result.reports.count, 1)
        XCTAssertTrue(result.reports[0].hasSuffix("[a:1] Budget 42"))
        XCTAssertEqual(try store.listNames(), ["a"])
    }

    @MainActor
    func testProceedRunsSecondRealToolAndSingleToolNeedsNoDecision() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = LocalWorkspaceStore(directory: root)
        try store.apply(store.preview(name: "a", text: "Budget 42\nRaum Zeder"), confirmedByOwner: true)
        let plan = try await Planner.prepare(goal: "Termin", query: "Budget", note: "a", available: { true }, propose: { _, _, _ in [.note, .search] }, elapsed: { 0 })
        let result = try await Planner.executeAdaptive(plan, workspace: root, confirmedByOwner: true, available: { true }, decide: { _, observation, next in
            XCTAssertEqual(observation, .init(operation: .note, included: 2, total: 2))
            XCTAssertEqual(next, .search)
            return .proceed
        }, elapsed: { 0 })
        XCTAssertNil(result.skipped)
        XCTAssertEqual(result.reports.count, 2)
        XCTAssertTrue(result.reports[1].hasSuffix("[a:1] Budget 42"))
        let single = try await Planner.prepare(goal: "Termin", query: "Budget", note: "", available: { true }, propose: { _, _, _ in [.search] }, elapsed: { 0 })
        let one = try await Planner.executeAdaptive(single, workspace: root, confirmedByOwner: true, available: { XCTFail("single operation"); return false }, decide: { _, _, _ in XCTFail("single operation"); return .finish }, elapsed: { 0 })
        XCTAssertEqual(one.reports.count, 1)
        XCTAssertNil(one.skipped)
    }

    @MainActor
    func testUnconfirmedFailedOrLateDecisionNeverReturnsPartialReports() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let plan = try await Planner.prepare(goal: "Budget", query: "Budget", note: "absent", available: { true }, propose: { _, _, _ in [.search, .note] }, elapsed: { 0 })
        do {
            _ = try await Planner.executeAdaptive(plan, workspace: root, confirmedByOwner: false, available: { XCTFail("unconfirmed"); return true }, decide: { _, _, _ in XCTFail("unconfirmed"); return .proceed }, elapsed: { 0 })
            XCTFail("unconfirmed plan accepted")
        } catch { XCTAssertEqual(error as? Planner.Failure, .denied) }
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.path))
        let store = LocalWorkspaceStore(directory: root)
        try store.apply(store.preview(name: "a", text: "Budget 42"), confirmedByOwner: true)
        var age: TimeInterval = 0
        do {
            _ = try await Planner.executeAdaptive(plan, workspace: root, confirmedByOwner: true, available: { true }, decide: { _, _, _ in age = 60; return .finish }, elapsed: { age })
            XCTFail("late output returned")
        } catch { XCTAssertEqual(error as? Planner.Failure, .expired) }
        do {
            _ = try await Planner.executeAdaptive(plan, workspace: root, confirmedByOwner: true, available: { true }, decide: { _, _, _ in .proceed }, elapsed: { 0 })
            XCTFail("missing second note accepted")
        } catch { XCTAssertEqual(error as? LocalNoteExcerpt.Failure, .missingNote) }
        XCTAssertEqual(try store.read(name: "a"), "Budget 42")
    }
}
