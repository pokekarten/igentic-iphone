import Foundation
import XCTest
@testable import iGenticApp

final class LocalReadDispatchIntegrationTests: XCTestCase {
    func testCheckpointProgressFollowsActualAdmissionAndRelease() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = LocalWorkspaceStore(directory: root)
        let restricted = ["DE", "89", "3704", "0044", "0532", "0130", "00"].joined()
        try store.apply(store.preview(name: "a", text: "Budget 42\nKonto " + restricted), confirmedByOwner: true)
        var stages: [LocalEvidenceTask.Step] = []
        XCTAssertThrowsError(try LocalEvidenceTask.run(query: restricted, mode: .literal, workspace: root) { stages.append($0) })
        XCTAssertTrue(stages.isEmpty)
        XCTAssertThrowsError(try LocalEvidenceTask.run(query: "Konto", mode: .literal, workspace: root) { stages.append($0) })
        XCTAssertEqual(stages, [.authorize])
        stages = []
        XCTAssertThrowsError(try LocalEvidenceTask.run(query: "Budget", mode: .literal, workspace: root) { stages.append($0) })
        XCTAssertEqual(stages, [.authorize])
        try store.apply(store.preview(name: "b", text: "Raum Zeder"), confirmedByOwner: true)
        stages = []
        let result = try LocalEvidenceTask.run(query: "Zeder", mode: .literal, workspace: root) { stages.append($0) }
        XCTAssertEqual(stages, [.authorize, .retrieve, .validate])
        XCTAssertTrue(result.report.hasSuffix("[b:1] Raum Zeder"))
        XCTAssertEqual(try store.read(name: "a"), "Budget 42\nKonto " + restricted)
    }
}
