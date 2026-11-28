import XCTest
@testable import iGenticApp

final class AgentLoopLocalTaskControllerTests: XCTestCase {
    @MainActor
    private func status() -> AgentLoopLocalStatus {
        .init(batteryFraction: 0.4, lowPowerModeEnabled: false, osVersion: "27")
    }

    @MainActor
    func testComposesActualWorkflowsWithoutCrossingPrivateResults() async {
        let controller = AgentLoopLocalTaskController()
        var calls: [String] = []
        let result = await controller.run(goal: .extended, readStatus: {
            calls.append("status"); return self.status()
        }, checkModel: { calls.append("readiness"); return false }, inspectCapabilities: {
            calls.append("capabilities"); return 4
        }, recognize: { calls.append("ocr"); return ["Synthetic heading", "Room Cedar"] }, select: { lines in
            calls.append("selection")
            XCTAssertEqual(lines, ["Synthetic heading", "Room Cedar"])
            return [2]
        }, elapsed: { 1 })
        XCTAssertEqual(result.outcome, .completed)
        XCTAssertEqual(result.completed, [.diagnostics, .document])
        XCTAssertEqual(calls, ["status", "readiness", "capabilities", "ocr", "selection"])
        XCTAssertEqual(result.localExcerpts, ["Room Cedar"])
        XCTAssertNotNil(result.localDiagnostics)
    }

    @MainActor
    func testInvalidDocumentNeverPublishesPartialReport() async {
        let result = await AgentLoopLocalTaskController().run(goal: .basic, readStatus: { self.status() },
            checkModel: { false }, recognize: { ["Synthetic text"] }, select: { _ in [2] }, elapsed: { 1 })
        XCTAssertEqual(result.outcome, .documentFailed)
        XCTAssertEqual(result.completed, [.diagnostics])
        XCTAssertNil(result.localDiagnostics)
        XCTAssertTrue(result.localExcerpts.isEmpty)
    }

    @MainActor
    func testFailedDiagnosticsNeverReadsDocument() async {
        let result = await AgentLoopLocalTaskController().run(goal: .extended, readStatus: { self.status() },
            checkModel: { false }, inspectCapabilities: { 129 }, recognize: {
                XCTFail("document must not start"); return []
            }, select: { _ in XCTFail("selection must not start"); return [] }, elapsed: { 1 })
        XCTAssertEqual(result.outcome, .diagnosticsFailed)
        XCTAssertTrue(result.completed.isEmpty)
        XCTAssertNil(result.localDiagnostics)
    }

    @MainActor
    func testDeadlineAndBackwardClockAreTerminal() async {
        for age in [60.0, 0.0, Double.nan] {
            var time = 1.0
            let result = await AgentLoopLocalTaskController().run(goal: .basic, readStatus: { self.status() },
                checkModel: { false }, recognize: { time = age; return ["Synthetic text"] }, select: { _ in
                    XCTFail("expired task must not select"); return [1]
                }, elapsed: { time })
            XCTAssertEqual(result.outcome, .expired)
            XCTAssertNil(result.localDiagnostics)
            XCTAssertTrue(result.localExcerpts.isEmpty)
        }
    }

    @MainActor
    func testFinalCheckpointCannotPublishExpiredOrRegressedResult() async {
        for age in [60.0, 0.0, Double.nan] {
            var time = 1.0
            let result = await AgentLoopLocalTaskController().run(goal: .basic, readStatus: { self.status() },
                checkModel: { false }, recognize: { ["Synthetic text"] }, select: { _ in [1] },
                elapsed: { time }, checkpoint: { stage in
                    if stage == .document { time = age }
                })
            XCTAssertEqual(result.outcome, .expired)
            XCTAssertEqual(result.completed, [.diagnostics, .document])
            XCTAssertNil(result.localDiagnostics)
            XCTAssertTrue(result.localExcerpts.isEmpty)
        }
    }

    @MainActor
    func testFinalCheckpointCancellationSuppressesPrivateResults() async {
        let task = Task { @MainActor in
            await AgentLoopLocalTaskController().run(goal: .basic, readStatus: { self.status() },
                checkModel: { false }, recognize: { ["Synthetic text"] }, select: { _ in [1] },
                elapsed: { 1 }, checkpoint: { stage in
                    if stage == .document { withUnsafeCurrentTask { $0?.cancel() } }
                })
        }
        let result = await task.value
        XCTAssertEqual(result.outcome, .cancelled)
        XCTAssertEqual(result.completed, [.diagnostics, .document])
        XCTAssertNil(result.localDiagnostics)
        XCTAssertTrue(result.localExcerpts.isEmpty)
    }

    @MainActor
    func testReentrantAndRepeatedCallCannotExecute() async {
        let controller = AgentLoopLocalTaskController()
        let first = await controller.run(goal: .basic, readStatus: { self.status() }, checkModel: { false }, recognize: {
            let nested = await controller.run(goal: .basic, readStatus: {
                XCTFail("reentrant read"); return self.status()
            }, checkModel: { false }, recognize: { [] }, select: { _ in [] }, elapsed: { 1 })
            XCTAssertEqual(nested.outcome, .alreadyStarted)
            return ["Synthetic text"]
        }, select: { _ in [1] }, elapsed: { 1 })
        XCTAssertEqual(first.outcome, .completed)
        let second = await controller.run(goal: .basic, readStatus: {
            XCTFail("repeat read"); return self.status()
        }, checkModel: { false }, recognize: { [] }, select: { _ in [] }, elapsed: { 1 })
        XCTAssertEqual(second.outcome, .alreadyStarted)
    }

    @MainActor
    func testCancellationDuringDocumentSuppressesResult() async {
        let task = Task { @MainActor in
            await AgentLoopLocalTaskController().run(goal: .basic, readStatus: { self.status() },
                checkModel: { false }, recognize: { ["Synthetic text"] }, select: { _ in
                    withUnsafeCurrentTask { $0?.cancel() }; return [1]
                }, elapsed: { 1 })
        }
        let result = await task.value
        XCTAssertEqual(result.outcome, .cancelled)
        XCTAssertNil(result.localDiagnostics)
        XCTAssertTrue(result.localExcerpts.isEmpty)
    }
}
