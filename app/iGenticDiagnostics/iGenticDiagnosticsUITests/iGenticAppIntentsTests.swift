import AppIntentsTesting
import Foundation
import XCTest

/// Out-of-process system-level integration test, not an in-app direct call.
@available(iOS 27.0, *)
final class iGenticAppIntentsTests: XCTestCase {
    /// The physical runner supplies the installed app identity through its
    /// xctestrun EnvironmentVariables. The simulator uses the repository ID.
    private var targetBundleIdentifier: String {
        ProcessInfo.processInfo.environment["IGENTIC_UI_TEST_TARGET_BUNDLE_ID"]
            ?? "org.example.iGenticDiagnostics"
    }

    @MainActor
    func testReadOnlyDeviceStatusIntentRunsThroughSystem() async throws {
        let app = XCUIApplication()
        app.activate()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15))
        let definitions = IntentDefinitions(bundleIdentifier: targetBundleIdentifier)
        let status = definitions.intents["iGenticDeviceStatusIntent"]
        let value = try await status.makeIntent().run().value.as(String.self)
        XCTAssertTrue(value.contains("iGentic iPhone: Akku"))
        XCTAssertTrue(value.contains("Stromsparmodus"))
        XCTAssertTrue(value.contains("ChatGPT-Verbindung nicht geprüft"))
        XCTAssertFalse(value.lowercased().contains("serial"))
    }

    @MainActor
    func testReadOnlyDiagnosticsIntentRunsThroughSystem() async throws {
        // Apple's AppIntentsTesting setup requires the owning app to have
        // launched before asking the system for its registered definitions.
        // Activate the existing process if an earlier intent test left it
        // running. A forced relaunch adds an unrelated termination gate.
        // This only opens our fixed read-only diagnostics app in the simulator.
        let app = XCUIApplication()
        app.activate()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15))
        // System metadata registration may lag the first foreground launch
        // on a cold simulator. Retry ONLY Apple's documented observed
        // registration-unavailable signal; never suppress unrelated failures.
        // All three actual dispatches must still complete and match exactly.
        for _ in 0..<3 {
            var output: String?
            for attempt in 0..<6 {
                do {
                    let definitions = IntentDefinitions(bundleIdentifier: targetBundleIdentifier)
                    let diagnostics = definitions.intents["iGenticReadOnlyDiagnosticsIntent"]
                    let result = try await diagnostics.makeIntent().run()
                    output = try result.value.as(String.self)
                    break
                } catch {
                    let failure = error as NSError
                    guard failure.domain == "AppIntentsServicesMetadataErrorDomain",
                          failure.code == 400, attempt < 5 else { throw error }
                    try await Task.sleep(for: .seconds(2))
                }
            }
            XCTAssertEqual(
                try XCTUnwrap(output),
                "iGentic diagnostics shortcut is available. This is a fixed demo response, not a device health check. No personal data was accessed."
            )
        }
    }

    @MainActor
    func testDeterministicLocalStatusLoopRunsThroughSystem() async throws {
        let app = XCUIApplication()
        app.activate()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15))

        // Exercise the real registered intent, not the Swift store directly.
        // No model API, network delegate, Mac worker or write action is needed.
        // Two completed tasks must have different correlation IDs.
        var previousTaskID: String?
        for _ in 0..<2 {
            let definitions = IntentDefinitions(bundleIdentifier: targetBundleIdentifier)
            let intent = definitions.intents["iGenticRunLocalStatusLoopIntent"]
            let output = try await intent.makeIntent().run().value.as(String.self)
            let payload = try XCTUnwrap(
                JSONSerialization.jsonObject(with: Data(output.utf8)) as? [String: Any]
            )
            XCTAssertEqual(payload["schema"] as? Int, 1)
            XCTAssertEqual(payload["stage"] as? String, "finished")
            XCTAssertEqual(payload["localStatusRead"] as? Bool, true)
            XCTAssertEqual(payload["remoteActionExecuted"] as? Bool, false)
            XCTAssertEqual(payload["ownerApproved"] as? Bool, false)
            XCTAssertNil(payload["nextPrompt"])
            let taskID = try XCTUnwrap(payload["taskId"] as? String)
            XCTAssertEqual(UUID(uuidString: taskID)?.uuidString.lowercased(), taskID)
            XCTAssertNotEqual(previousTaskID, taskID)
            previousTaskID = taskID
            let observation = try XCTUnwrap(payload["observation"] as? String)
            XCTAssertTrue(observation.contains("iGentic iPhone: Akku"))
            XCTAssertTrue(observation.contains("ChatGPT-Verbindung nicht geprüft"))
        }
    }

    @MainActor
    func testLocalDiagnosticAgentReturnsBoundedSystemReceipt() async throws {
        let app = XCUIApplication()
        app.activate()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15))
        let definitions = IntentDefinitions(bundleIdentifier: targetBundleIdentifier)
        let intent = definitions.intents["iGenticRunLocalDiagnosticAgentIntent"]
        // Dispatch only once; never retry a model call with uncertain outcome.
        let output = try await intent.makeIntent().run().value.as(String.self)
        let fields = output.components(separatedBy: "; ")
        XCTAssertEqual(fields.count, 5)
        guard fields.count == 5 else { return }
        XCTAssertTrue(fields[0].hasPrefix("outcome="))
        XCTAssertTrue(fields[1].hasPrefix("modelTurns="))
        XCTAssertTrue(fields[2].hasPrefix("steps="))
        XCTAssertTrue(fields[3].hasPrefix("reportPrepared="))
        XCTAssertTrue(fields[4].hasPrefix("attemptID="))
        let attemptID = String(fields[4].dropFirst("attemptID=".count))
        XCTAssertEqual(UUID(uuidString: attemptID)?.uuidString.lowercased(), attemptID)
        let outcome = String(fields[0].dropFirst("outcome=".count))
        let turns = try XCTUnwrap(Int(fields[1].dropFirst("modelTurns=".count)))
        let steps = fields[2].dropFirst("steps=".count).split(separator: ",").map(String.init)
        let prepared = String(fields[3].dropFirst("reportPrepared=".count))
        let reads: Set<String> = ["status.read", "model.readiness", "capabilities.read"]
        XCTAssertTrue(["completed", "modelUnavailable", "rejectedProposal", "failed", "cancelled", "expired"].contains(outcome))
        XCTAssertTrue((0...4).contains(turns))
        XCTAssertTrue(Set(steps).isSubset(of: reads.union(["finish"])))
        XCTAssertEqual(Set(steps).count, steps.count)
        XCTAssertLessThanOrEqual(steps.count, turns)
        if outcome == "completed" {
            XCTAssertEqual(turns, 4)
            XCTAssertEqual(steps.last, "finish")
            XCTAssertEqual(Set(steps.dropLast()), reads)
            XCTAssertEqual(prepared, "true")
        } else {
            XCTAssertEqual(prepared, "false")
            XCTAssertFalse(steps.contains("finish"))
            if outcome == "modelUnavailable" {
                XCTAssertEqual(turns, 0)
                XCTAssertTrue(steps.isEmpty)
            }
        }
        // The simulator may legitimately lack Apple Intelligence. This test
        // establishes system dispatch and receipt shape, not hardware inference.
    }

    @MainActor
    func testLocalModelReadinessIntentRunsWithoutMacOrGeneration() async throws {
        // The actual system App Intents path, not an in-process direct perform().
        let app = XCUIApplication()
        app.activate()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15))
        let codes: Set<String> = [
            "available", "notConfigured", "disabledByPolicy", "unsupportedPlatform",
            "deviceNotEligible", "appleIntelligenceNotEnabled", "modelNotReady",
            "unsupportedLocale", "unknownSystemCondition"
        ]
        let prefix = "iGentic local AI readiness: "
        let suffix = ". No prompt was processed or sent. This is not a device health check."
        for _ in 0..<2 {
            var returned: String?
            // Cold installs can register the owning app's metadata a little
            // after the first foreground launch. Retry only that precise
            // transient system registration code, never arbitrary failures.
            for attempt in 0..<6 {
                do {
                    let definitions = IntentDefinitions(bundleIdentifier: targetBundleIdentifier)
                    let readiness = definitions.intents["iGenticLocalModelReadinessIntent"]
                    let result = try await readiness.makeIntent().run()
                    returned = try result.value.as(String.self)
                    break
                } catch {
                    let failure = error as NSError
                    guard failure.domain == "AppIntentsServicesMetadataErrorDomain",
                          failure.code == 400, attempt < 5 else { throw error }
                    try await Task.sleep(for: .seconds(2))
                }
            }
            let output = try XCTUnwrap(returned)
            XCTAssertTrue(output.hasPrefix(prefix), output)
            XCTAssertTrue(output.hasSuffix(suffix), output)
            let code = String(output.dropFirst(prefix.count).dropLast(suffix.count))
            XCTAssertTrue(codes.contains(code), "Unknown readiness code")
        }
    }
}

#if targetEnvironment(simulator)
/// Runs only after the existing UI suite on its disposable CI simulator.
/// No ChatGPT or other model invocation: the reply is a fixed test fixture.
@available(iOS 27.0, *)
final class iGenticKIExchangeSystemTests: XCTestCase {
    @MainActor
    func testSyntheticReplyReturnsToOriginalTicketThroughSystem() async throws {
        let app = XCUIApplication()
        app.activate()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15))
        let definitions = IntentDefinitions(bundleIdentifier: "org.example.iGenticDiagnostics")
        let start = definitions.intents["iGenticStartAILoopIntent"]
        let read = definitions.intents["iGenticReadAILoopTicketIntent"]
        let receive = definitions.intents["iGenticReceiveAILoopAnswerIntent"]
        let task = "Synthetischer Systemtest der KI-Rückgabe."
        let answer = "IGENTIC-SYSTEM-REPLY"
        let initial = try await start.makeIntent(instruction: task).run().value.as(String.self)
        let ticket = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(initial.utf8)) as? [String: Any])
        XCTAssertEqual(Set(ticket.keys), Set(["schema", "taskId", "prompt"]))
        XCTAssertEqual(ticket["schema"] as? Int, 1)
        let taskID = try XCTUnwrap(ticket["taskId"] as? String)
        XCTAssertEqual(UUID(uuidString: taskID)?.uuidString.lowercased(), taskID)
        let prompt = try XCTUnwrap(ticket["prompt"] as? String)
        XCTAssertTrue(prompt.hasSuffix("Aufgabe:\n" + task))
        XCTAssertFalse(prompt.contains(taskID))
        let pending = try await read.makeIntent().run().value.as(String.self)
        XCTAssertEqual(pending, initial)
        let wrongID = UUID().uuidString.lowercased()
        XCTAssertNotEqual(wrongID, taskID)
        do {
            _ = try await receive.makeIntent(answer: answer, taskID: wrongID).run()
            XCTFail("Wrong task ID must be rejected")
        } catch { /* The unchanged pending ticket is checked below. */ }
        let stillPending = try await read.makeIntent().run().value.as(String.self)
        XCTAssertEqual(stillPending, initial)
        // Report only a synthetic correlation ID for independent host readback.
        print("IGENTIC_SYSTEM_KI_TASK_ID=\(taskID)")
        let receipt = try await receive.makeIntent(answer: answer, taskID: taskID).run().value.as(String.self)
        XCTAssertTrue(receipt.contains("Keine iPhone-Aktion ausgeführt"))
        do {
            _ = try await receive.makeIntent(answer: "Replay fixture", taskID: taskID).run()
            XCTFail("Replay must be rejected")
        } catch { /* The independent journal must retain the first reply. */ }
        do {
            _ = try await read.makeIntent().run()
            XCTFail("Answered ticket must not be sent again")
        } catch { /* Expected after successful receipt. */ }
    }
}
#endif
