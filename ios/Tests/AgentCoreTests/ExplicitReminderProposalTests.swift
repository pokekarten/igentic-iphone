import Foundation
import XCTest
@testable import AgentCore

private actor CountingExplicitGenerator: ReminderIntentGenerating {
    private(set) var calls = 0
    func generate(instruction: String, temporalContext: ReminderProposalTemporalContext) async throws -> ReminderIntentCandidate {
        calls += 1
        throw ReminderIntentGenerationError.unavailable
    }
}

final class ExplicitReminderProposalTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_795_340_000)
    private let classification = DataClassification(level: .contextualPrivateData, reason: "Synthetic fixture")

    private func assess(_ instruction: String, generator: CountingExplicitGenerator, zone: String = "Europe/Berlin") async -> ReminderDraftProposalAssessment {
        await ReminderDraftProposalService(runtime: AppleFoundationModelsRuntime(availabilityOverride: .modelNotReady), generator: generator)
            .assess(instruction: instruction, trustedDataClassification: classification, now: now, timeZoneIdentifier: zone)
    }

    func testExactGermanAndEnglishRequestsWorkWithoutAvailableModel() async {
        let generator = CountingExplicitGenerator()
        for prefix in ["Erinnerung:", "Reminder:"] {
            let result = await assess("\(prefix) 2027-01-15 18:05 | Demo-Pflanze gießen", generator: generator)
            guard case .proposed(let draft) = result.outcome else { return XCTFail("Expected deterministic draft: \(result.outcome)") }
            XCTAssertEqual(draft.title.value, "Demo-Pflanze gießen")
            XCTAssertEqual(draft.due.year, 2027)
            XCTAssertEqual(draft.due.month, 1)
            XCTAssertEqual(draft.due.day, 15)
            XCTAssertEqual(draft.due.hour, 18)
            XCTAssertEqual(draft.due.minute, 5)
            XCTAssertEqual(draft.due.timeZoneIdentifier, "Europe/Berlin")
        }
        let calls = await generator.calls
        XCTAssertEqual(calls, 0)
    }

    func testMalformedExplicitSyntaxNeverBecomesModelRequest() async {
        let generator = CountingExplicitGenerator()
        for instruction in ["Erinnerung: morgen | Demo", "Reminder: 2027-1-15 18:05 | Demo", "Erinnerung: 2027-01-15 18:05 | Demo | extra", "Reminder: 2027-01-15 18:05", "Reminder: 2027-01-15 18:05Z | Demo"] {
            let result = await assess(instruction, generator: generator)
            XCTAssertEqual(result.outcome, .invalidProposal)
            XCTAssertEqual(result.rejectionReason, .invalidExplicitFormat)
        }
        let calls = await generator.calls
        XCTAssertEqual(calls, 0)
    }

    func testExplicitRequestsShareDateAndTitleValidation() async {
        let generator = CountingExplicitGenerator()
        let cases: [(String, ReminderDraftRejectionReason)] = [
            ("2027-02-30 18:05 | Demo", .invalidLocalDate),
            ("2027-03-28 02:30 | Demo", .invalidLocalDate),
            ("2027-10-31 02:30 | Demo", .invalidLocalDate),
            ("2026-01-15 18:05 | Demo", .dateNotFuture),
            ("2027-01-15 18:05 | ", .titleRejected),
            ("2027-01-15 18:05 | Demo\u{202E}", .titleRejected)
        ]
        for (fields, reason) in cases {
            let result = await assess("Erinnerung: " + fields, generator: generator)
            XCTAssertEqual(result.outcome, .invalidProposal)
            XCTAssertEqual(result.rejectionReason, reason)
        }
        let calls = await generator.calls
        XCTAssertEqual(calls, 0)
    }

    func testPrivacyAndRuntimeGateRemainInForce() async {
        let generator = CountingExplicitGenerator()
        let sensitive = await assess("Erinnerung: 2027-01-15 18:05 | sample@example.org", generator: generator)
        XCTAssertEqual(sensitive.outcome, .inputRejected)
        let unknownZone = await assess("Reminder: 2027-01-15 18:05 | Demo", generator: generator, zone: "not/a-zone")
        XCTAssertEqual(unknownZone.outcome, .inputRejected)
        let ordinary = await assess("Erinnere mich irgendwann an die Demo-Pflanze.", generator: generator)
        XCTAssertEqual(ordinary.outcome, .modelUnavailable)
        let calls = await generator.calls
        XCTAssertEqual(calls, 0)
    }
}
