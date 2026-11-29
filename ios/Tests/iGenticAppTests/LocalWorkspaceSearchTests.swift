import Foundation
import XCTest
@testable import iGenticApp

final class LocalWorkspaceSearchTests: XCTestCase {
    func testCaseInsensitiveSearchIsStableAndReturnsMetadataOnly() throws {
        let notes = ["z": "Zeder\nZEDER\nother", "a": "Raum Zeder", "b": "no match"]
        var reads: [String] = []
        let hits = try LocalWorkspaceSearch.search(query: " zeder ", list: { ["z", "b", "a"] }, read: {
            reads.append($0); return notes[$0]
        })
        XCTAssertEqual(reads, ["a", "b", "z"])
        XCTAssertEqual(hits, [.init(name: "a", matchingLines: 1), .init(name: "z", matchingLines: 2)])
    }

    func testLiteralQueryDoesNotInterpretRegex() throws {
        XCTAssertEqual(try LocalWorkspaceSearch.search(query: ".*", list: { ["a", "b"] }, read: {
            $0 == "a" ? "literal .*" : "any text"
        }), [.init(name: "a", matchingLines: 1)])
    }

    func testInvalidQueryRejectedBeforeListing() {
        for query in ["", "   ", "x\ny", "x\u{0}", String(repeating: "ä", count: 65)] {
            XCTAssertThrowsError(try LocalWorkspaceSearch.search(query: query, list: {
                XCTFail("invalid query must not list"); return []
            }, read: { _ in XCTFail("must not read"); return nil })) {
                XCTAssertEqual($0 as? LocalWorkspaceSearch.Failure, .invalidQuery)
            }
        }
    }

    func testInvalidScopeRejectedBeforeReading() {
        for names in [["a", "a"], ["../private"], (0...64).map(String.init)] {
            XCTAssertThrowsError(try LocalWorkspaceSearch.search(query: "x", list: { names }, read: { _ in
                XCTFail("invalid scope must not read"); return nil
            })) { XCTAssertEqual($0 as? LocalWorkspaceSearch.Failure, .invalidScope) }
        }
    }

    func testMissingOversizedOrUnreadableNoteFailsEntireSearch() {
        for invalid in [nil, String(repeating: "x", count: 8193)] as [String?] {
            XCTAssertThrowsError(try LocalWorkspaceSearch.search(query: "x", list: { ["a", "b"] }, read: {
                $0 == "a" ? "x" : invalid
            })) { XCTAssertEqual($0 as? LocalWorkspaceSearch.Failure, .unavailableNote) }
        }
        XCTAssertThrowsError(try LocalWorkspaceSearch.search(query: "x", list: { ["a", "b"] }, read: {
            if $0 == "b" { throw LocalWorkspaceSearch.Failure.invalidScope }
            return "x"
        }))
    }

    func testEmptyAndUnmatchedScopesHaveNoHits() throws {
        XCTAssertEqual(try LocalWorkspaceSearch.search(query: "x", list: { [] }, read: { _ in
            XCTFail("empty scope must not read"); return nil
        }), [])
        XCTAssertEqual(try LocalWorkspaceSearch.search(query: "x", list: { ["a"] }, read: { _ in "\nno match\n" }), [])
    }
}


extension LocalWorkspaceSearchTests {
    private func withWorkspace(_ body: (LocalWorkspaceStore, URL) throws -> Void) throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        try body(LocalWorkspaceStore(directory: dir), dir)
    }

    func testRealWorkspaceSearchAcrossStoreInstancesIsReadOnly() throws {
        try withWorkspace { store, dir in
            try store.apply(try store.preview(name: "a", text: "Raum Zeder\nZEDER"), confirmedByOwner: true)
            try store.apply(try store.preview(name: "b", text: "anderer Raum"), confirmedByOwner: true)
            let before = try Data(contentsOf: dir.appendingPathComponent("a.txt"))
            let reopened = LocalWorkspaceStore(directory: dir)
            XCTAssertEqual(try LocalWorkspaceSearch.search(query: "zeder", store: reopened),
                           [.init(name: "a", matchingLines: 2)])
            XCTAssertEqual(try LocalWorkspaceSearch.search(query: "fehlt", store: reopened), [])
            XCTAssertEqual(try Data(contentsOf: dir.appendingPathComponent("a.txt")), before)
            XCTAssertEqual(try reopened.listNames(), ["a", "b"])
        }
    }

    func testRealWorkspaceRejectsSymlinkAndOversize() throws {
        try withWorkspace { store, dir in
            try store.apply(try store.preview(name: "a", text: "Zeder"), confirmedByOwner: true)
            let alias = dir.appendingPathComponent("alias.txt")
            try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: dir.appendingPathComponent("a.txt"))
            XCTAssertThrowsError(try LocalWorkspaceSearch.search(query: "Zeder", store: store))
            try FileManager.default.removeItem(at: alias)
            try Data(repeating: 65, count: 8193).write(to: alias)
            XCTAssertThrowsError(try LocalWorkspaceSearch.search(query: "Zeder", store: store))
        }
    }

    func testRealWorkspaceScanLimitsAndNoRecursion() throws {
        try withWorkspace { store, dir in
            try store.apply(try store.preview(name: "a", text: "Zeder"), confirmedByOwner: true)
            let nested = dir.appendingPathComponent("subdir", isDirectory: true)
            try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: false)
            try Data("Zeder".utf8).write(to: nested.appendingPathComponent("hidden.txt"))
            XCTAssertEqual(try LocalWorkspaceSearch.search(query: "Zeder", store: store), [.init(name: "a", matchingLines: 1)])
            for i in 0..<127 { try Data().write(to: dir.appendingPathComponent("ignored-\(i).bin")) }
            XCTAssertThrowsError(try LocalWorkspaceSearch.search(query: "Zeder", store: store)) {
                XCTAssertEqual($0 as? LocalWorkspaceSearch.Failure, .invalidScope)
            }
        }
        try withWorkspace { store, dir in
            _ = try store.listNames()
            for i in 0..<65 { try Data("Zeder".utf8).write(to: dir.appendingPathComponent("n\(i).txt")) }
            XCTAssertThrowsError(try LocalWorkspaceSearch.search(query: "Zeder", store: store)) {
                XCTAssertEqual($0 as? LocalWorkspaceSearch.Failure, .invalidScope)
            }
        }
    }
}


extension LocalWorkspaceSearchTests {
    func testAllTermsAcrossLinesAndDeterministicRanking() throws {
        let notes = ["a": "Raum Zeder", "b": "Zeder\nRaum\nZEDER", "c": "Raum", "d": "Raum Zedern", "e": "Zeder Raum"]
        let hits = try LocalWorkspaceSearch.search(query: "Zeder RAUM Zeder", mode: .allTerms,
            list: { ["e", "d", "c", "b", "a"] }, read: { notes[$0] })
        XCTAssertEqual(hits, [.init(name: "b", matchingLines: 3), .init(name: "a", matchingLines: 1), .init(name: "e", matchingLines: 1)])
        XCTAssertEqual(try LocalWorkspaceSearch.search(query: "Zeder Raum", list: { ["a", "b", "e"] }, read: { notes[$0] }),
                       [.init(name: "e", matchingLines: 1)])
    }

    func testAllTermsUnicodeAndInvalidQueries() throws {
        XCTAssertEqual(try LocalWorkspaceSearch.search(query: "MÜNCHEN, 2026", mode: .allTerms,
            list: { ["a", "b"] }, read: { $0 == "a" ? "Mu\u{308}nchen\n2026" : "München 20260" }),
            [.init(name: "a", matchingLines: 2)])
        for query in [".*", "a b c d e f g h i"] {
            XCTAssertThrowsError(try LocalWorkspaceSearch.search(query: query, mode: .allTerms,
                list: { XCTFail("invalid query must not list"); return [] }, read: { _ in nil })) {
                XCTAssertEqual($0 as? LocalWorkspaceSearch.Failure, .invalidQuery)
            }
        }
    }

    func testAllTermsRealStoreReadOnlyAndFailClosed() throws {
        try withWorkspace { store, dir in
            try store.apply(try store.preview(name: "a", text: "Project Cedar\nBudget 42"), confirmedByOwner: true)
            let before = try Data(contentsOf: dir.appendingPathComponent("a.txt"))
            XCTAssertEqual(try LocalWorkspaceSearch.search(query: "cedar budget", mode: .allTerms, store: store),
                           [.init(name: "a", matchingLines: 2)])
            XCTAssertEqual(try Data(contentsOf: dir.appendingPathComponent("a.txt")), before)
            try Data(repeating: 65, count: 8193).write(to: dir.appendingPathComponent("b.txt"))
            XCTAssertThrowsError(try LocalWorkspaceSearch.search(query: "cedar budget", mode: .allTerms, store: store))
        }
    }
}

extension LocalWorkspaceSearchTests {
    func testReportPreservesWholeLinesAndSourceNumbersWithoutReadingTwice() throws {
        let notes = ["b": "Budget 42\nRaum Zeder", "a": "Raum Zeder\n\nBudget 17\nother", "c": "Budget only"]
        var reads: [String] = []
        let report = try LocalWorkspaceSearch.report(query: "budget zeder", mode: .allTerms,
            list: { ["c", "b", "a"] }, read: { reads.append($0); return notes[$0] })
        XCTAssertEqual(reads, ["a", "b", "c"])
        XCTAssertEqual(report.includedLines, 4)
        XCTAssertEqual(report.matchingLines, 4)
        XCTAssertTrue(report.text.contains("Suchtext: budget zeder (alle Wörter)"))
        XCTAssertTrue(report.text.hasSuffix("[a:1] Raum Zeder\n[a:3] Budget 17\n[b:1] Budget 42\n[b:2] Raum Zeder"))
        XCTAssertFalse(report.text.contains("Budget only"))
    }

    func testReportBoundsAndDisclosesOmittedLines() throws {
        let note = "x" + String(repeating: "ä", count: 256) + "\n" + Array(repeating: "x", count: 12).joined(separator: "\n")
        let report = try LocalWorkspaceSearch.report(query: "x", list: { ["a"] }, read: { _ in note })
        XCTAssertEqual(report.matchingLines, 13)
        XCTAssertEqual(report.includedLines, 8)
        XCTAssertTrue(report.text.contains("Ausgelassen (Zeilen-/Größenlimit): 5."))
        XCTAssertTrue(report.text.contains("[a:2] x"))
        XCTAssertFalse(report.text.contains("[a:1]"))
        XCTAssertLessThanOrEqual(report.text.utf8.count, LocalWorkspaceStore.maximumTextBytes)
    }

    func testReportToOwnerApprovedNoteAcrossStoreInstances() throws {
        try withWorkspace { store, dir in
            try store.apply(try store.preview(name: "quelle", text: "Termin Freitag\nkein Treffer"), confirmedByOwner: true)
            let report = try LocalWorkspaceSearch.report(query: "Termin", store: store)
            XCTAssertEqual(try store.listNames(), ["quelle"])
            let preview = try store.preview(name: "suchbericht", text: report.text)
            XCTAssertThrowsError(try store.apply(preview, confirmedByOwner: false))
            XCTAssertNil(try store.read(name: "suchbericht"))
            try store.apply(preview, confirmedByOwner: true)
            let reopened = LocalWorkspaceStore(directory: dir)
            XCTAssertEqual(try reopened.read(name: "suchbericht"), report.text)
            XCTAssertEqual(try reopened.read(name: "quelle"), "Termin Freitag\nkein Treffer")
        }
    }

    func testReportRejectsInvalidScopeAndDoesNotReturnPartialEvidence() throws {
        XCTAssertThrowsError(try LocalWorkspaceSearch.report(query: "x", list: { ["a", "b"] }, read: {
            $0 == "a" ? "x" : nil
        }))
        let empty = try LocalWorkspaceSearch.report(query: "x", list: { ["a"] }, read: { _ in "no match" })
        XCTAssertEqual(empty.includedLines, 0)
        XCTAssertEqual(empty.matchingLines, 0)
        XCTAssertThrowsError(try LocalWorkspaceSearch.report(query: "", list: {
            XCTFail("invalid query must not read"); return []
        }, read: { _ in nil }))
    }
}
