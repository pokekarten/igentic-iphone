import XCTest
@testable import iGenticApp

final class AgentHomeCommandRouterTests: XCTestCase {
    func testTypedFirstPartyNavigationCatalogHasExactlyFourReadOnlyTools() {
        let tools = AgentHomeCapabilityCatalog.navigationTools()
        XCTAssertEqual(tools.count, 4)
        XCTAssertEqual(Set(tools.map(\.name)).count, 4)
        XCTAssertTrue(tools.allSatisfy {
            $0.actionRisk == .read && $0.requiredDataLevel == .publicData
        })
        XCTAssertTrue(tools.allSatisfy { $0.name.hasPrefix("igentic.own_app.navigate.") })
    }

    func testAllNavigableDestinationsPassLocalPolicyOnly() {
        let destinations: [AgentHomeDestination] = [
            .offlineTools, .reminderDraft, .discovery, .diagnostics
        ]
        for destination in destinations {
            XCTAssertNotNil(AgentHomeCapabilityCatalog.definition(for: destination))
            XCTAssertTrue(AgentHomeCapabilityCatalog.canNavigate(to: destination))
        }
        XCTAssertNil(AgentHomeCapabilityCatalog.definition(for: .unsupported))
        XCTAssertFalse(AgentHomeCapabilityCatalog.canNavigate(to: .unsupported))
        XCTAssertFalse(AgentHomeCommandRouter.preview("Bitte WhatsApp öffnen").canOpenOwnedScreen)
    }

    func testReminderIsOnlyNavigationProposal() {
        let p = AgentHomeCommandRouter.preview("Erinnere mich morgen an die Pflanze")
        XCTAssertEqual(p.destination, .reminderDraft)
        XCTAssertTrue(p.canOpenOwnedScreen)
        XCTAssertTrue(p.explanation.contains("Freigabe"))
    }

    func testRequestedReminderTaskRoutesToTheReviewableDraft() {
        let request = "Erstelle eine Erinnerung für morgen um 9 Uhr."
        let preview = AgentHomeCommandRouter.previewForDisplay(request)
        XCTAssertEqual(preview.displayText, request)
        XCTAssertEqual(preview.proposal.destination, .reminderDraft)
        XCTAssertTrue(preview.proposal.canOpenOwnedScreen)
        XCTAssertTrue(preview.proposal.explanation.contains("separater Freigabe"))
    }

    func testExistingOfflineFunctionsAreDiscoverable() {
        XCTAssertEqual(AgentHomeCommandRouter.preview("Offline Textentwurf").destination, .offlineTools)
        XCTAssertEqual(AgentHomeCommandRouter.preview("Bildtext OCR").destination, .offlineTools)
    }

    func testDiscoveryAndDiagnosticRoutes() {
        XCTAssertEqual(AgentHomeCommandRouter.preview("Explore").destination, .discovery)
        XCTAssertEqual(AgentHomeCommandRouter.preview("Status").destination, .diagnostics)
    }

    func testUnknownAndBlankCommandsNeverBecomeActions() {
        XCTAssertEqual(AgentHomeCommandRouter.preview(" ").destination, .unsupported)
        XCTAssertEqual(AgentHomeCommandRouter.preview("Ändere meinen Hintergrund").destination, .unsupported)
        XCTAssertFalse(AgentHomeCommandRouter.preview("Öffne WhatsApp").canOpenOwnedScreen)
    }

    func testUIEnvelopeDoesNotHideUnsupportedSuffixAfterCharacterLimit() {
        let prefix = "Erinnere mich"
            + String(repeating: " ", count: 512 - "Erinnere mich".count)
        XCTAssertEqual(prefix.count, 512)
        XCTAssertEqual(AgentHomeCommandRouter.preview(prefix).destination, .reminderDraft)

        let fullRequest = prefix + " schicke eine SMS an alle"
        let displayed = AgentHomeCommandRouter.previewForDisplay(fullRequest)
        XCTAssertEqual(displayed.proposal.destination, .unsupported)
        XCTAssertFalse(displayed.proposal.canOpenOwnedScreen)
        XCTAssertEqual(displayed.displayText, "Eingabe zu lang – nicht verarbeitet.")
        XCTAssertFalse(displayed.displayText.contains("Erinnere mich"))
    }

    func testUIEnvelopeRetainsExactShortInputAndProposal() {
        let task = "Erinnere mich morgen an die Pflanze"
        let displayed = AgentHomeCommandRouter.previewForDisplay(task)
        XCTAssertEqual(displayed.displayText, task)
        XCTAssertEqual(displayed.proposal.destination, .reminderDraft)

        let mixed = AgentHomeCommandRouter.previewForDisplay("Status und Erinnerung")
        XCTAssertEqual(mixed.displayText, "Status und Erinnerung")
        XCTAssertEqual(mixed.proposal.destination, .unsupported)
    }

    func testNoSilentPrefixTruncationOrEmbeddedNull() {
        let long = "Erinnere mich morgen an die Pflanze "
            + String(repeating: "x", count: 510)
            + " und schicke eine Nachricht"
        XCTAssertEqual(AgentHomeCommandRouter.preview(long).destination, .unsupported)
        XCTAssertEqual(AgentHomeCommandRouter.preview("Status" + String(UnicodeScalar(0)!) + " lesen").destination, .unsupported)
    }

    func testMixedLocalDestinationsAreNotGuessed() {
        let examples = [
            "Erinnerung und Status",
            "Erinnere mich und öffne offline Text",
            "Offline Text und Diagnose",
            "Status und Explore"
        ]
        for example in examples {
            XCTAssertEqual(AgentHomeCommandRouter.preview(example).destination, .unsupported,
                           "unexpected routing")
        }
    }

    func testUnsupportedMessagingAndSystemActionsTakePrecedence() {
        let examples = [
            "Schicke die Erinnerung an alle Kontakte",
            "Bitte verschicke meinen Status per Nachricht",
            "Teile eine Offline-Notiz",
            "Erinnerung per Mail verschicken",
            "Installiere eine App und prüfe Status",
            "Ändere die iPhone Einstellungen und lies Status"
        ]
        for example in examples {
            XCTAssertEqual(AgentHomeCommandRouter.preview(example).destination, .unsupported,
                           "unexpected routing")
        }
    }

    func testSimpleGermanAndEnglishDestinationsRemainUsable() {
        XCTAssertEqual(AgentHomeCommandRouter.preview("Remind me tomorrow").destination, .reminderDraft)
        XCTAssertEqual(AgentHomeCommandRouter.preview("Vorlesen").destination, .offlineTools)
        XCTAssertEqual(AgentHomeCommandRouter.preview("ENTDECKEN").destination, .discovery)
        XCTAssertEqual(AgentHomeCommandRouter.preview("Verbindung prüfen").destination, .diagnostics)
    }

    func testSensitiveMutationCommandsCannotBeReclassifiedAsReminder() {
        XCTAssertEqual(AgentHomeCommandRouter.preview("Lösche alle Erinnerungen").destination, .unsupported)
        XCTAssertEqual(AgentHomeCommandRouter.preview("Sende meine Erinnerung als SMS").destination, .unsupported)
    }
}
