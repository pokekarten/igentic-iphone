import Foundation
import XCTest
@testable import iGenticApp

final class LocalWorkspaceSourceDraftTests: XCTestCase {
    @MainActor
    private func run(_ journal: AgentLoopLocalTaskJournal, keyword: String = "Ort") async throws -> AgentLoopLocalTaskController.Result {
        try await AgentLoopLocalTaskController.runKeywordTask(journal: journal, keywords: [keyword],
            readStatus: { .init(batteryFraction: 0.4, lowPowerModeEnabled: false, osVersion: "27") },
            checkModel: { false }, recognize: { ["Ort: Zeder", "Beginn: 14:30"] }, elapsed: { 1 })
    }

    @MainActor
    func testNativeDocumentToKnowledgeRoundTripRequiresExplicitSave() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let journal = AgentLoopLocalTaskJournal(url: dir.appendingPathComponent("task.json"))
        let notes = dir.appendingPathComponent("notes")
        let store = LocalWorkspaceStore(directory: notes)
        let result = try await run(journal)
        let draft = try LocalWorkspaceSourceDraft.prepare(result: result, name: "dokument", journal: journal, store: store)
        XCTAssertEqual(draft.attemptID, result.attemptID)
        XCTAssertEqual(draft.preview.proposed, "Ort: Zeder")
        XCTAssertNotNil(result.localDiagnostics)
        XCTAssertNil(try store.read(name: "dokument"))
        XCTAssertThrowsError(try draft.save(journal: journal, store: store, confirmedByOwner: false)) {
            XCTAssertEqual($0 as? LocalWorkspaceError, .confirmationRequired)
        }
        XCTAssertNil(try store.read(name: "dokument"))
        try draft.save(journal: journal, store: store, confirmedByOwner: true)
        let reopened = LocalWorkspaceStore(directory: notes)
        XCTAssertEqual(try reopened.read(name: "dokument"), "Ort: Zeder")
        XCTAssertEqual(try LocalWorkspaceSearch.search(query: "Zeder", store: reopened), [.init(name: "dokument", matchingLines: 1)])
        XCTAssertFalse(String(decoding: try Data(contentsOf: dir.appendingPathComponent("task.json")), as: UTF8.self).contains("Zeder"))
    }

    @MainActor
    func testChangedNoteRejectsOldPreviewWithoutOverwrite() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let journal = AgentLoopLocalTaskJournal(url: dir.appendingPathComponent("task.json"))
        let store = LocalWorkspaceStore(directory: dir.appendingPathComponent("notes"))
        try store.apply(try store.preview(name: "dokument", text: "alt"), confirmedByOwner: true)
        let result = try await run(journal)
        let draft = try LocalWorkspaceSourceDraft.prepare(result: result, name: "dokument", journal: journal, store: store)
        XCTAssertEqual(draft.preview.previous, "alt")
        try store.apply(try store.preview(name: "dokument", text: "neu"), confirmedByOwner: true)
        XCTAssertThrowsError(try draft.save(journal: journal, store: store, confirmedByOwner: true)) {
            XCTAssertEqual($0 as? LocalWorkspaceError, .stalePreview)
        }
        XCTAssertEqual(try store.read(name: "dokument"), "neu")
    }

    @MainActor
    func testSupersededAttemptAndFailedTaskCannotCreateOrSaveDraft() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let journal = AgentLoopLocalTaskJournal(url: dir.appendingPathComponent("task.json"))
        let store = LocalWorkspaceStore(directory: dir.appendingPathComponent("notes"))
        let result = try await run(journal)
        let draft = try LocalWorkspaceSourceDraft.prepare(result: result, name: "dokument", journal: journal, store: store)
        let failed = try await run(journal, keyword: "fehlend")
        XCTAssertEqual(failed.outcome, .documentFailed)
        XCTAssertThrowsError(try LocalWorkspaceSourceDraft.prepare(result: failed, name: "dokument", journal: journal, store: store)) {
            XCTAssertEqual($0 as? LocalWorkspaceSourceDraft.Failure, .invalidResult)
        }
        XCTAssertThrowsError(try LocalWorkspaceSourceDraft.prepare(result: result, name: "dokument", journal: journal, store: store)) {
            XCTAssertEqual($0 as? LocalWorkspaceSourceDraft.Failure, .staleAttempt)
        }
        XCTAssertThrowsError(try draft.save(journal: journal, store: store, confirmedByOwner: true)) {
            XCTAssertEqual($0 as? LocalWorkspaceSourceDraft.Failure, .staleAttempt)
        }
        XCTAssertNil(try store.read(name: "dokument"))
    }

    @MainActor
    func testUnjournaledAndInvalidExcerptsRejected() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let journal = AgentLoopLocalTaskJournal(url: dir.appendingPathComponent("task.json"))
        let store = LocalWorkspaceStore(directory: dir.appendingPathComponent("notes"))
        let valid = try await run(journal)
        for excerpts in [[], [""], ["a\nb"], [String(repeating: "ä", count: 257)], ["a", "b", "c", "d"]] {
            let invalid = AgentLoopLocalTaskController.Result(outcome: .completed, completed: [.diagnostics, .document],
                localDiagnostics: nil, localExcerpts: excerpts, attemptID: valid.attemptID)
            XCTAssertThrowsError(try LocalWorkspaceSourceDraft.prepare(result: invalid, name: "dokument", journal: journal, store: store))
        }
        let unjournaled = AgentLoopLocalTaskController.Result(outcome: .completed, completed: [.diagnostics, .document],
            localDiagnostics: nil, localExcerpts: ["Ort: Zeder"])
        XCTAssertThrowsError(try LocalWorkspaceSourceDraft.prepare(result: unjournaled, name: "dokument", journal: journal, store: store))
        XCTAssertNil(try store.read(name: "dokument"))
    }
}
