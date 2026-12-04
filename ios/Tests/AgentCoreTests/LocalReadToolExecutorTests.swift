import Foundation
import XCTest
@testable import AgentCore

final class LocalReadToolExecutorTests: XCTestCase {
    typealias Executor = LocalReadToolExecutor<String>

    private static func binding(_ intent: TaskIntent = .findFile, risk: ActionRisk = .read,
                         level: DataSensitivityLevel = .contextualPrivateData,
                         name: String? = nil, invoke: @escaping (String) throws -> String) -> Executor.Binding {
        .init(intent: intent, definition: .init(name: name ?? intent.rawValue, requiredDataLevel: level,
              actionRisk: risk, description: "Synthetic read"), invoke: invoke, releaseText: { $0 })
    }

    func testDispatchesOnlySelectedRegisteredRead() throws {
        var calls: [TaskIntent] = []
        let executor = try Executor(bindings: [Self.binding { query in
            calls.append(.findFile); return "Found " + query
        }, Self.binding(.summarizeNote) { query in
            calls.append(.summarizeNote); return "Excerpt " + query
        }])
        let audit = AuditLog()
        XCTAssertEqual(try executor.execute(.init(userText: "Budget", intent: .findFile, actionRisk: .read), audit: audit), "Found Budget")
        XCTAssertEqual(calls, [.findFile])
        XCTAssertEqual(try executor.execute(.init(userText: "Raum", intent: .summarizeNote, actionRisk: .read), audit: audit), "Excerpt Raum")
        XCTAssertEqual(calls, [.findFile, .summarizeNote])
        XCTAssertTrue(audit.allEvents().contains { $0.type == .routeSelected })
        XCTAssertFalse(audit.allEvents().contains { $0.message.contains("Budget") || $0.message.contains("Raum") })
    }

    func testRegistrationAndAdmissionFailClosed() throws {
        let never: (String) throws -> String = { _ in XCTFail("unexpected invocation"); return "" }
        let good = Self.binding(invoke: never)
        for bad in [[good, good], [Self.binding(risk: .execute, invoke: never)],
                    [Self.binding(.createReminder, invoke: never)], [Self.binding(name: "wrong", invoke: never)]] {
            XCTAssertThrowsError(try Executor(bindings: bad)) { XCTAssertEqual($0 as? Executor.Failure, .invalidBinding) }
        }
        let executor = try Executor(bindings: [good])
        let audit = AuditLog()
        XCTAssertThrowsError(try executor.execute(.init(userText: "x", intent: .summarizeNote, actionRisk: .read), audit: audit))
        XCTAssertThrowsError(try executor.execute(.init(userText: "x", intent: .findFile, actionRisk: .execute), audit: audit))
        XCTAssertThrowsError(try executor.execute(.init(userText: "x", intent: .findFile, actionRisk: .read, requestedDelegationTarget: .trustedMac), audit: audit))
        let restricted = ["DE", "89", "3704", "0044", "0532", "0130", "00"].joined()
        XCTAssertThrowsError(try executor.execute(.init(userText: restricted, intent: .findFile, actionRisk: .read), audit: audit))
        let privateTool = try Executor(bindings: [Self.binding(level: .restrictedSensitiveData, invoke: never)])
        XCTAssertThrowsError(try privateTool.execute(.init(userText: "x", intent: .findFile, actionRisk: .read), audit: audit))
    }

    func testActualOutputReclassifiedAndBoundedBeforeRelease() throws {
        let restricted = ["DE", "89", "3704", "0044", "0532", "0130", "00"].joined()
        let audit = AuditLog()
        let task = TaskRequest(userText: "Budget", intent: .findFile, actionRisk: .read)
        let executor = try Executor(bindings: [Self.binding { _ in restricted }])
        XCTAssertThrowsError(try executor.execute(task, audit: audit)) { XCTAssertEqual($0 as? Executor.Failure, .policyDenied) }
        XCTAssertTrue(audit.allEvents().contains { $0.type == .blocked && $0.dataSensitivity == .restrictedSensitiveData })
        XCTAssertFalse(audit.allEvents().contains { $0.message.contains(restricted) })
        let oversized = try Executor(bindings: [Self.binding { _ in "12345" }], maximumOutputBytes: 4)
        XCTAssertThrowsError(try oversized.execute(task, audit: AuditLog())) { XCTAssertEqual($0 as? Executor.Failure, .outputTooLarge) }
    }

    func testCancellationAfterAdapterDiscardsOutput() async {
        let worker = Task.detached { () throws -> String in
            let binding = LocalReadToolExecutor<String>.Binding(intent: .findFile,
                definition: .init(name: "findFile", requiredDataLevel: .contextualPrivateData,
                    actionRisk: .read, description: "Synthetic read"), invoke: { _ in
                    withUnsafeCurrentTask { $0?.cancel() }
                    return "unreleased"
                }, releaseText: { $0 })
            let executor = try LocalReadToolExecutor<String>(bindings: [binding])
            return try executor.execute(.init(userText: "Budget", intent: .findFile, actionRisk: .read), audit: AuditLog())
        }
        do { _ = try await worker.value; XCTFail("cancelled output escaped") }
        catch { XCTAssertTrue(error is CancellationError) }
    }
}
