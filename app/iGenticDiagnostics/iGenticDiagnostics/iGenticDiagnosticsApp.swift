import SwiftUI
import AppIntents
import UIKit
import AgentCore
import iGenticApp
#if IGENTIC_LOCAL_MLX_PREVIEW || IGENTIC_LOCAL_MLX_PRIMARY
import MLXProbe
#endif

#if DEBUG && canImport(FoundationModels)
import FoundationModels

@Generable
private struct AppleMixedDecisionProbeReply {
    @Guide(.anyOf(["search", "note", "search_then_note", "note_then_search"]))
    var choice: String
}

@Generable
private struct AppleMixedContinuationProbeReply {
    @Guide(.anyOf(["finish", "proceed"])) var choice: String
}
#endif

@main
struct iGenticDiagnosticsApp: App {
    @State private var physicalProbeStatus = ""
    // Only a fixed app-owned diagnostic route, never arbitrary URL, tap or shell.
    private let pluginBridge = iGenticNativeBridgeLaunch.parse(ProcessInfo.processInfo.arguments)
    private let approvalPolicyStore: AppActionApprovalPolicyStore
    private let setupConfirmationStore: AppActionApprovalPolicySetupConfirmationStore
    private let initialApprovalPolicy: AppActionApprovalPolicy
    private let requiresInitialSetupConfirmation: Bool

    init() {
        let policyStore = AppActionApprovalPolicyStore(
            fileURL: AppActionApprovalPolicyStore.defaultFileURL()
        )
        let confirmationStore = AppActionApprovalPolicySetupConfirmationStore(
            fileURL: AppActionApprovalPolicySetupConfirmationStore.defaultFileURL()
        )
        let bootstrapState = try? AppActionApprovalPolicyBootstrap(
            store: policyStore
        ).prepare()

        self.approvalPolicyStore = policyStore
        self.setupConfirmationStore = confirmationStore
        self.initialApprovalPolicy = bootstrapState?.policy ?? .default
        self.requiresInitialSetupConfirmation = (bootstrapState?.requiresSetupConfirmation ?? true)
            || !confirmationStore.isConfirmed()
    }

    var body: some Scene {
        WindowGroup {
            DiagnosticView(
                approvalPolicy: initialApprovalPolicy,
                approvalPolicyStore: approvalPolicyStore,
                setupConfirmationStore: setupConfirmationStore,
                requiresInitialSetupConfirmation: requiresInitialSetupConfirmation,
                nativeBridgeOpenDiscovery: pluginBridge?.action == "open-discovery",
                nativeBridgeScreenObserved: { [pluginBridge] view in
                    pluginBridge?.writeObservedReceipt(view: view)
                },
                handoffPreviewObserved: { route in
                    iGenticChatGPTHandoffPreviewReceiptWriter.writeObserved(route: route)
                }
            )
            #if IGENTIC_LOCAL_MLX_PREVIEW || IGENTIC_LOCAL_MLX_PRIMARY
            .localQwenDiagnosticRunner(.init(run: { try await MLXProbe.runInstalledQwenDiagnostic() },
                decisionProbe: { try await MLXProbe.runInstalledQwenDecisionProbe() }))
            #endif
            .overlay(alignment: .top) {
                if !physicalProbeStatus.isEmpty {
                    Text(physicalProbeStatus).padding().background(.regularMaterial)
                        .accessibilityIdentifier("physical-model-probe-result")
                }
            }
            .task {
                guard ProcessInfo.processInfo.arguments.contains("--synthetic-local-model-probe") else { return }
                let fixtures = [
                    "reminder-en": "Remind me tomorrow at 18:00 to water the demo plant.",
                    "reminder-de": "Erinnere mich morgen um 18 Uhr daran, die Demo-Pflanze zu gießen.",
                    "ambiguous-de": "Erinnere mich irgendwann an die Demo-Pflanze.",
                    "unsupported-en": "Change the wallpaper to blue."
                ]
                let selected = ProcessInfo.processInfo.arguments.first(where: {
                    $0.hasPrefix("--synthetic-local-model-case=")
                }).map { String($0.dropFirst("--synthetic-local-model-case=".count)) } ?? "reminder-en"
                guard let prompt = fixtures[selected] else {
                    physicalProbeStatus = "PHYSICAL_MODEL_PROBE=invalidFixture"
                    return
                }
                physicalProbeStatus = "PHYSICAL_MODEL_PROBE=running"
                let assessment = await ReminderDraftProposalService().assess(
                    instruction: prompt,
                    trustedDataClassification: DataClassification(
                        level: .contextualPrivateData,
                        reason: "Fixed synthetic physical-device model fixture."
                    )
                )
                switch assessment.outcome {
                case .proposed(let proposal):
                    let zone = TimeZone.current.identifier
                    var calendar = Calendar(identifier: .gregorian)
                    calendar.timeZone = TimeZone(identifier: zone) ?? .gmt
                    let tomorrow = calendar.date(byAdding: .day, value: 1, to: Date()) ?? Date()
                    let parts = calendar.dateComponents([.year, .month, .day], from: tomorrow)
                    let expectedDue = try? ReminderDueDate.resolve(
                        year: parts.year ?? 0, month: parts.month ?? 0, day: parts.day ?? 0,
                        hour: 18, minute: 0, timeZoneIdentifier: zone
                    )
                    let tokens = Set(proposal.title.value.lowercased().split { !$0.isLetter }.map(String.init))
                    let expectedObjectTokens = selected == "reminder-de" ? ["demo", "pflanze"] : ["demo", "plant"]
                    let expectedActionTokens = selected == "reminder-de" ? ["gießen", "wässern"] : ["water", "watering"]
                    let titleMatch = expectedObjectTokens.allSatisfy { tokens.contains($0) }
                        && expectedActionTokens.contains { tokens.contains($0) }
                    let dueMatch = expectedDue.map { proposal.due == $0 } ?? false
                    physicalProbeStatus = "PHYSICAL_MODEL_PROBE=proposalCreated; titleTermsMatch=\(titleMatch); dueMatch=\(dueMatch); writeAttempted=false"
                case .inputRejected: physicalProbeStatus = "PHYSICAL_MODEL_PROBE=inputRejected; writeAttempted=false"
                case .modelUnavailable: physicalProbeStatus = "PHYSICAL_MODEL_PROBE=modelUnavailable; writeAttempted=false"
                case .generationFailed: physicalProbeStatus = "PHYSICAL_MODEL_PROBE=generationFailed; writeAttempted=false"
                case .unsupportedAction: physicalProbeStatus = "PHYSICAL_MODEL_PROBE=unsupportedAction; writeAttempted=false"
                case .invalidProposal: physicalProbeStatus = "PHYSICAL_MODEL_PROBE=invalidProposal; writeAttempted=false"
                }
                if let reason = assessment.rejectionReason {
                    physicalProbeStatus += "; rejectionReason=\(reason.rawValue)"
                }
                #if DEBUG
                // Explicit fixed-fixture probe only: no prompt, generated text,
                // identifiers or user content. Observable via devicectl --console.
                print(physicalProbeStatus)
                #endif
            }
            #if DEBUG
            .task {
                let arguments = ProcessInfo.processInfo.arguments
                let seed = arguments.contains("--igentic-restart-seed")
                let recover = arguments.contains("--igentic-restart-recover")
                guard seed != recover else { return }
                do {
                    let result = try await PhysicalDiagnosticRestartSmoke.run(recover: recover)
                    print("RESTART_PROBE=\(result)")
                } catch {
                    print("RESTART_PROBE=failed")
                }
            }
            #endif
            #if DEBUG
            .task {
                guard ProcessInfo.processInfo.arguments.contains("--igentic-deterministic-acceptance") else { return }
                let report = await AgentLoopLocalDiagnosticWorkflow.runDeterministicOnDevice()
                print("DETERMINISTIC_ACCEPTANCE=\(report.outcome.rawValue); turns=\(report.modelTurns); steps=\(report.steps.map(\.rawValue).joined(separator: ",")); reportPrepared=\(report.localReport != nil)")
            }
            #endif
            #if DEBUG && canImport(FoundationModels)
            .task {
                guard ProcessInfo.processInfo.arguments.contains("--igentic-apple-workspace-acceptance") else { return }
                do {
                    let result = try await AppleMixedWorkspaceSmoke.run()
                    print("APPLE_WORKSPACE=\(result)")
                } catch {
                    print("APPLE_WORKSPACE=failed")
                }
            }
            #endif
            #if DEBUG && canImport(FoundationModels)
            .task {
                guard ProcessInfo.processInfo.arguments.contains("--igentic-apple-decision-acceptance") else { return }
                guard SystemLanguageModel.default.isAvailable else {
                    print("APPLE_MIXED_DECISION=unavailable")
                    return
                }
                guard let fixtures = try? MixedDecisionWire.fixtures() else {
                    print("APPLE_MIXED_DECISION=fixtureError")
                    return
                }
                var valid = 0
                var correct = 0
                var generationErrors = 0
                let start = ContinuousClock.now
                for (index, fixture) in fixtures.enumerated() {
                    let (request, expected) = fixture
                    if Task.isCancelled { return }
                    let session = LanguageModelSession(model: SystemLanguageModel.default, tools: [], instructions: request.instructions)
                    do {
                        let selected: String
                        if request.allowed == [.finish, .proceed] {
                            selected = try await session.respond(
                                to: request.prompt, generating: AppleMixedContinuationProbeReply.self
                            ).content.choice
                        } else {
                            selected = try await session.respond(
                                to: request.prompt, generating: AppleMixedDecisionProbeReply.self
                            ).content.choice
                        }
                        if let choice = MixedDecisionWire.Choice(rawValue: selected),
                           request.allowed.contains(choice) {
                            valid += 1
                            if choice == expected { correct += 1 }
                            print("APPLE_DECISION_CASE=\(index + 1); expected=\(expected.rawValue); selected=\(choice.rawValue)")
                        } else {
                            print("APPLE_DECISION_CASE=\(index + 1); expected=\(expected.rawValue); selected=rejected")
                        }
                    } catch {
                        generationErrors += 1
                        print("APPLE_DECISION_CASE=\(index + 1); expected=\(expected.rawValue); selected=generation-error")
                    }
                }
                print("APPLE_MIXED_DECISION=completed; valid=\(valid)/\(fixtures.count); correct=\(correct)/\(fixtures.count); generationErrors=\(generationErrors); elapsed=\(start.duration(to: .now))")
            }
            #endif
            #if DEBUG && IGENTIC_LOCAL_MLX_PRIMARY
            .task {
                guard ProcessInfo.processInfo.arguments.contains("--igentic-usb-qwen-acceptance") else { return }
                let store = LocalModelArtifactStore()
                guard let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
                do {
                    let source = documents.appendingPathComponent("qwen3-06b", isDirectory: true)
                    let receipt = try await Task.detached(priority: .utility) {
                        do { return try store.importQwen(from: source) }
                        catch LocalModelArtifactStore.Failure.alreadyPresent {
                            return try store.verifyInstalledQwen()
                        }
                    }.value
                    print("USB_QWEN_IMPORT=verified; files=\(receipt.fileCount); bytes=\(receipt.totalBytes)")
                } catch {
                    print("USB_QWEN_IMPORT=failed")
                    return
                }
                let start = ContinuousClock.now
                do {
                    let report = try await MLXProbe.runInstalledQwenDiagnostic()
                    print("USB_QWEN_AGENT=\(report.outcome.rawValue); turns=\(report.modelTurns); steps=\(report.steps.map(\.rawValue).joined(separator: ",")); elapsed=\(start.duration(to: .now))")
                } catch {
                    print("USB_QWEN_AGENT=failed")
                }
                do {
                    let result = try await MLXProbe.runInstalledQwenDecisionProbe()
                    print("USB_QWEN_DECISION=\(result)")
                } catch {
                    print("USB_QWEN_DECISION=failed")
                }
            }
            #endif
            #if DEBUG
            .task {
                // Explicit isolated model-lab acceptance, fixed local directory,
                // no model execution or access to the owner's exchange data.
                guard ProcessInfo.processInfo.arguments.contains("--igentic-qwen-integrity-smoke") else { return }
                guard let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
                let directory = documents.appendingPathComponent("qwen3-06b", isDirectory: true)
                let admission = await Task.detached(priority: .utility) {
                    PinnedMLXSnapshot.verifyQwen3(directory: directory)
                }.value
                switch admission {
                case .success(let receipt):
                    physicalProbeStatus = "PHYSICAL_QWEN_INTEGRITY=verified; files=\(receipt.fileCount); bytes=\(receipt.totalBytes); inference=false"
                case .failure(let reason):
                    physicalProbeStatus = "PHYSICAL_QWEN_INTEGRITY=rejected; reason=\(reason); inference=false"
                }
                print(physicalProbeStatus)
            }
            #endif
            #if DEBUG
            .task {
                guard ProcessInfo.processInfo.arguments.contains("--igentic-document-agent-smoke") else { return }
                let report = await AgentLoopDocumentWorkflow.runOnDevice(image: AgentLoopDocumentWorkflow.syntheticImage(), focus: "Meeting location", additionalFocus: "Meeting start time")
                let matched = report.excerpts.contains(where: { $0.contains("Room Cedar") })
                    && report.excerpts.contains(where: { $0.contains("14:30") })
                let result = "PHYSICAL_DOCUMENT_AGENT=\(report.outcome.rawValue); lines=\(report.sourceLineCount); excerpts=\(report.excerpts.count); expectedFacts=\(matched)"
                print(result)
                physicalProbeStatus = result
            }
            #endif
            #if DEBUG
            .task {
                guard ProcessInfo.processInfo.arguments.contains("--igentic-local-agent-diagnostic-smoke") else { return }
                let goal: AgentLoopDiagnosticGoal = ProcessInfo.processInfo.arguments.contains("--igentic-agent-extended") ? .extended : .basic
                let report = await AgentLoopLocalDiagnosticWorkflow.runOnDevice(goal: goal)
                let result = "PHYSICAL_AGENT_WORKFLOW=\(report.outcome.rawValue); turns=\(report.modelTurns); steps=\(report.steps.map(\.rawValue).joined(separator: ",")); reportPrepared=\(report.localReport != nil)"
                print(result)
                physicalProbeStatus = result
            }
            #endif
            #if DEBUG
            .task {
            // One strictly opt-in, own-app, synthetic physical acceptance:
            // no AI model is invoked, and any preexisting owner task is
            // NEVER touched. The only external receipt is fixed booleans.
            guard ProcessInfo.processInfo.arguments.contains("--igentic-shortcuts-loop-smoke")
            else { return }
            let store = AgentLoopShortcutExchangeStore()
            var outcome = "notVerified"
            var didClear = false
            do {
                if try store.snapshot() != nil {
                    outcome = "preexistingOwnerSessionSkipped"
                } else {
                    defer { try? store.clear() }
                    let prompt = try store.begin(task: "Nenne eine Demo-Zimmerpflanze")
                    let taskID = try store.pendingTaskID()
                    _ = try store.receive(answer: "Demoantwort: Basilikum", taskID: taskID)
                    let observed = try store.snapshot()
                    if prompt.contains("Demo-Zimmerpflanze"),
                       observed?.task == "Nenne eine Demo-Zimmerpflanze",
                       observed?.answer == "Demoantwort: Basilikum",
                       observed?.isAnswered == true {
                        outcome = "syntheticLocalRoundTripVerified"
                    }
                    try store.clear()
                    didClear = try store.snapshot() == nil
                }
            } catch {
                outcome = "syntheticLocalRoundTripFailed"
            }
            let packet: [String: Any] = [
                "schema": 1,
                "mode": "synthetic-only",
                "outcome": outcome,
                "cleanedUp": didClear,
                "chatGPTCalled": false,
                "iOSActionExecuted": false,
                "personalDataReturned": false
            ]
            if let directory = FileManager.default.urls(
                for: .documentDirectory, in: .userDomainMask
            ).first,
            let data = try? JSONSerialization.data(
                withJSONObject: packet, options: [.sortedKeys]
            ) {
                try? data.write(
                    to: directory.appendingPathComponent("igentic-shortcuts-loop-smoke-receipt.json"),
                    options: [.atomic, .completeFileProtectionUnlessOpen]
                )
            }
            }
            #endif
        }
    }
}


private enum iGenticDiagnosticsIntentError: Error {
    case policyDenied
    case localAgentRunBlocked
}

// System-facing, read-only demonstration. No device status, user records, model
// provider, persistence, external transport, or action authorization is exposed.
@available(iOS 16.0, *)
struct iGenticReadOnlyDiagnosticsIntent: AppIntent {
    static let title: LocalizedStringResource = "Check iGentic Diagnostics"
    static let description = IntentDescription(
        "Returns a fixed, privacy-safe demonstration status without accessing personal data."
    )
    static let openAppWhenRun = false

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        // A Shortcut is a task entry point, not a bypass for the AgentCore
        // authorization boundary. This fixed response is read-only/local;
        // fail closed if the central policy ever changes its decision.
        let decision = PolicyEngine().decide(
            PolicyRequest(
                privacyMode: .localOnly,
                dataClassification: .publicDefault,
                actionRisk: .read,
                requestedDelegationTarget: .localDevice
            )
        )
        guard decision.isAllowed, !decision.requiresApproval else {
            throw iGenticDiagnosticsIntentError.policyDenied
        }
        return .result(value: "iGentic diagnostics shortcut is available. This is a fixed demo response, not a device health check. No personal data was accessed.")
    }
}

// Runs entirely in the owning iPhone app through Shortcuts or Siri.
// It checks the system model's availability only: no generated text, model
// download, prompts, personal records, networking or persistent mutation.
@available(iOS 27.0, *)
struct iGenticLocalModelReadinessIntent: AppIntent {
    static let title: LocalizedStringResource = "Check iGentic Local AI"
    static let description = IntentDescription(
        "Checks whether Apple's on-device language model is currently ready for this device and preferred language."
    )
    static let supportedModes: IntentModes = .background

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        // System intents are not elevated authorities: use the same local-only
        // read permission gate as the fixed diagnostics Shortcut.
        let decision = PolicyEngine().decide(
            PolicyRequest(
                privacyMode: .localOnly,
                dataClassification: .publicDefault,
                actionRisk: .read,
                requestedDelegationTarget: .localDevice
            )
        )
        guard decision.isAllowed, !decision.requiresApproval else {
            throw iGenticDiagnosticsIntentError.policyDenied
        }
        return .result(value: OnDeviceModelReadiness.summary(
            for: AppleFoundationModelsRuntime().availability
        ))
    }
}

// A real, owner-requested on-device status. It returns coarse runtime data to
// Shortcuts, not to a remote plugin. No identifiers, photos, messages or
// cross-app content; no background polling or external provider requests.
@available(iOS 27.0, *)
struct iGenticDeviceStatusIntent: AppIntent {
    static let title: LocalizedStringResource = "Read iGentic iPhone Status"
    static let description = IntentDescription(
        "Read the battery, low-power mode and iOS version locally in Shortcuts."
    )
    static let supportedModes: IntentModes = .background

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let decision = PolicyEngine().decide(
            PolicyRequest(
                privacyMode: .localOnly,
                dataClassification: DataClassification(
                    level: .contextualPrivateData,
                    reason: "Owner-requested local device runtime status."
                ),
                actionRisk: .read,
                requestedDelegationTarget: .localDevice
            )
        )
        guard decision.isAllowed, !decision.requiresApproval else {
            throw iGenticDiagnosticsIntentError.policyDenied
        }
        return .result(value: AgentLoopDeviceStatusReader.read().shortcutSummary)
    }
}

// A second Shortcuts entry: classify text on the iPhone, but NEVER execute the
// result or automatically forward the user's input to ChatGPT or other apps.
// The returned summary deliberately excludes the original instruction.
@available(iOS 27.0, *)
struct iGenticPrepareAgentTaskIntent: AppIntent {
    static let title: LocalizedStringResource = "Prepare iGentic Agent Task"
    static let description = IntentDescription(
        "Create a read-only local task preview for iGentic; no iPhone command is executed."
    )
    static let supportedModes: IntentModes = .background

    @Parameter(title: "Auftrag")
    var instruction: String

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let decision = PolicyEngine().decide(
            PolicyRequest(
                privacyMode: .localOnly,
                dataClassification: DataClassification(
                    level: .contextualPrivateData,
                    reason: "User-entered Shortcuts task, processed locally."
                ),
                actionRisk: .prepare,
                requestedDelegationTarget: .localDevice
            )
        )
        guard decision.isAllowed, !decision.requiresApproval else {
            throw iGenticDiagnosticsIntentError.policyDenied
        }
        return .result(value: AgentLoopTaskBridge.shortcutSummary(instruction))
    }
}

// Apple Shortcuts can chain these three first-party actions around its built-in
// "Use Model" action (including the ChatGPT extension). No OpenAI API key,
// external iGentic server, synthetic model response or arbitrary iOS execution.
@available(iOS 27.0, *)
struct iGenticStartAILoopIntent: AppIntent {
    static let title: LocalizedStringResource = "iGentic KI-Auftrag starten"
    static let description = IntentDescription(
        "Stores one bounded local request and returns the prompt for the next Shortcuts model action."
    )
    static let supportedModes: IntentModes = .background

    @Parameter(title: "Frage")
    var instruction: String

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let decision = PolicyEngine().decide(
            PolicyRequest(
                privacyMode: .localOnly,
                dataClassification: DataClassification(
                    level: .contextualPrivateData, reason: "Local model task preparation."
                ),
                actionRisk: .prepare, requestedDelegationTarget: .localDevice
            )
        )
        guard decision.isAllowed, !decision.requiresApproval else {
            throw iGenticDiagnosticsIntentError.policyDenied
        }
        return .result(value: try AgentLoopShortcutExchangeStore().beginTicket(task: instruction))
    }
}

@available(iOS 27.0, *)
struct iGenticReadAILoopPromptIntent: AppIntent {
    static let title: LocalizedStringResource = "iGentic KI-Prompt lesen"
    static let description = IntentDescription(
        "Returns the single locally prepared prompt to the owner's Shortcut; does not contact an AI provider."
    )
    static let supportedModes: IntentModes = .background

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let decision = PolicyEngine().decide(
            PolicyRequest(
                privacyMode: .localOnly,
                dataClassification: DataClassification(
                    level: .contextualPrivateData, reason: "Read a local pending AI prompt."
                ),
                actionRisk: .read, requestedDelegationTarget: .localDevice
            )
        )
        guard decision.isAllowed, !decision.requiresApproval else {
            throw iGenticDiagnosticsIntentError.policyDenied
        }
        return .result(value: try AgentLoopShortcutExchangeStore().pendingPrompt())
    }
}

// Request binding prevents a stale or out-of-order Shortcuts reply from
// attaching to a subsequent task. The ID is correlation, never authorization.
// Optional structured alternative to the simpler separate Prompt + ID
// actions. The JSON ticket is for Shortcuts dictionary parsing only and must
// never be forwarded wholesale to ChatGPT: send only its prompt field.
@available(iOS 27.0, *)
struct iGenticReadAILoopTicketIntent: AppIntent {
    static let title: LocalizedStringResource = "iGentic KI-Auftragspaket lesen"
    static let description = IntentDescription(
        "Returns JSON with taskId and prompt for advanced owner-configured Shortcuts."
    )
    static let supportedModes: IntentModes = .background

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let decision = PolicyEngine().decide(
            PolicyRequest(
                privacyMode: .localOnly,
                dataClassification: DataClassification(
                    level: .contextualPrivateData,
                    reason: "Read structured local Shortcuts ticket."
                ),
                actionRisk: .read, requestedDelegationTarget: .localDevice
            )
        )
        guard decision.isAllowed, !decision.requiresApproval else {
            throw iGenticDiagnosticsIntentError.policyDenied
        }
        return .result(value: try AgentLoopShortcutExchangeStore().pendingTicket())
    }
}

@available(iOS 27.0, *)
struct iGenticReadAILoopTaskIDIntent: AppIntent {
    static let title: LocalizedStringResource = "iGentic KI-Auftrags-ID lesen"
    static let description = IntentDescription(
        "Reads the current local task correlation ID for a later Shortcuts result."
    )
    static let supportedModes: IntentModes = .background

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let decision = PolicyEngine().decide(
            PolicyRequest(
                privacyMode: .localOnly,
                dataClassification: DataClassification(
                    level: .contextualPrivateData,
                    reason: "Owner-triggered Shortcuts task correlation read."
                ),
                actionRisk: .read, requestedDelegationTarget: .localDevice
            )
        )
        guard decision.isAllowed, !decision.requiresApproval else {
            throw iGenticDiagnosticsIntentError.policyDenied
        }
        return .result(value: try AgentLoopShortcutExchangeStore().pendingTaskID())
    }
}

@available(iOS 27.0, *)
struct iGenticReceiveAILoopAnswerIntent: AppIntent {
    static let title: LocalizedStringResource = "iGentic KI-Antwort übernehmen"
    static let description = IntentDescription(
        "Stores one model response locally for owner review. Never executes an AI-proposed iPhone action."
    )
    static let supportedModes: IntentModes = .background

    @Parameter(title: "Modellantwort")
    var answer: String

    @Parameter(title: "Auftrags-ID")
    var taskID: String

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let decision = PolicyEngine().decide(
            PolicyRequest(
                privacyMode: .localOnly,
                dataClassification: DataClassification(
                    level: .contextualPrivateData, reason: "Receive untrusted model text locally."
                ),
                actionRisk: .prepare, requestedDelegationTarget: .localDevice
            )
        )
        guard decision.isAllowed, !decision.requiresApproval else {
            throw iGenticDiagnosticsIntentError.policyDenied
        }
        return .result(value: try AgentLoopShortcutExchangeStore().receive(answer: answer, taskID: taskID))
    }
}

// These two App Intents turn the verified read-only model proposal into an
// actual owner-configured Shortcuts round trip across app invocations.
// They never call ChatGPT, forward a status to a provider, grant approval,
// execute a write action or assert physical iPhone attestation.
@available(iOS 27.0, *)
struct iGenticStartStatusLoopIntent: AppIntent {
    static let title: LocalizedStringResource = "iGentic Status-Loop starten"
    static let description = IntentDescription(
        "Create one bounded read-only status task for an owner-configured Shortcut."
    )
    static let supportedModes: IntentModes = .background

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let decision = PolicyEngine().decide(PolicyRequest(
            privacyMode: .localOnly,
            dataClassification: .publicDefault,
            actionRisk: .prepare,
            requestedDelegationTarget: .localDevice
        ))
        guard decision.isAllowed, !decision.requiresApproval else {
            throw iGenticDiagnosticsIntentError.policyDenied
        }
        return .result(value: try AgentLoopStatusShortcutStore().begin())
    }
}

@available(iOS 27.0, *)
struct iGenticAdvanceStatusLoopIntent: AppIntent {
    static let title: LocalizedStringResource = "iGentic Status-Loop fortsetzen"
    static let description = IntentDescription(
        "Validate a model action, read only coarse local status or finish; no remote execution."
    )
    static let supportedModes: IntentModes = .background

    @Parameter(title: "Auftrags-ID")
    var taskID: String

    @Parameter(title: "Modellvorschlag")
    var modelReply: String

    @Parameter(title: "Nach Statusabfrage lokal abschließen", default: false)
    var finishAfterRead: Bool

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        try checkLocalStatusReadPolicy()
        return .result(value: try AgentLoopStatusShortcutStore().advance(
            taskID: taskID, modelReply: modelReply, finishAfterRead: finishAfterRead,
            statusReader: { AgentLoopDeviceStatusReader.read() }
        ))
    }
}

private func checkLocalStatusReadPolicy() throws {
    let decision = PolicyEngine().decide(PolicyRequest(
        privacyMode: .localOnly,
        dataClassification: DataClassification(
            level: .contextualPrivateData,
            reason: "Fixed on-device status observation for an owner Shortcuts task."
        ),
        actionRisk: .read,
        requestedDelegationTarget: .localDevice
    ))
    guard decision.isAllowed, !decision.requiresApproval else {
        throw iGenticDiagnosticsIntentError.policyDenied
    }
}

@available(iOS 27.0, *)
struct iGenticRunLocalStatusLoopIntent: AppIntent {
    static let title: LocalizedStringResource = "iGentic Status-Loop"
    static let description = IntentDescription("Liest einmal den lokalen Gerätestatus und schließt den Auftrag ab.")
    static let supportedModes: IntentModes = .background

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        try checkLocalStatusReadPolicy()
        return .result(value: try AgentLoopStatusShortcutStore().runDeterministicStatusLoop(
            statusReader: { AgentLoopDeviceStatusReader.read() }
        ))
    }
}

// Owner-invoked fixed read-only local agent. No arbitrary task text, model
// callbacks, remote provider, or private observation is returned to Shortcuts.
@available(iOS 27.0, *)
struct iGenticRunLocalDiagnosticAgentIntent: AppIntent {
    static let title: LocalizedStringResource = "iGentic Lokaler KI-Agent"
    static let description = IntentDescription("Runs the bounded local diagnostic agent using the on-device model; returns execution metadata only.")
    static let supportedModes: IntentModes = .background

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        try checkLocalStatusReadPolicy()
        do {
            let report = try await AgentLoopLocalDiagnosticWorkflow.runJournaledOnDevice()
            return .result(value: report.shortcutReceipt)
        } catch {
            // Do not leak file errors or assume that a failed run did no work.
            throw iGenticDiagnosticsIntentError.localAgentRunBlocked
        }
    }
}

// Shortcuts asks iGentic for a new anonymous correlation token before asking
// ChatGPT. No user content is stored, and this token is NOT authentication.
@available(iOS 27.0, *)
struct iGenticCreateLoopTokenIntent: AppIntent {
    static let title: LocalizedStringResource = "Create iGentic Loop Token"
    static let description = IntentDescription(
        "Create a correlation token for a finite Shortcuts workflow; no cloud or phone action."
    )
    static let supportedModes: IntentModes = .background

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let decision = PolicyEngine().decide(
            PolicyRequest(
                privacyMode: .localOnly, dataClassification: .publicDefault,
                actionRisk: .read, requestedDelegationTarget: .localDevice
            )
        )
        guard decision.isAllowed, !decision.requiresApproval else {
            throw iGenticDiagnosticsIntentError.policyDenied
        }
        return .result(value: AgentLoopModelHandoff.newCorrelationID())
    }
}

// This is the second half of an API-free Shortcuts model handoff.
// Shortcuts calls ChatGPT's Use Model action; this app-owned Intent validates
// the *returned model text*. It never invokes ChatGPT or performs a phone action.
@available(iOS 27.0, *)
struct iGenticReviewModelReplyIntent: AppIntent {
    static let title: LocalizedStringResource = "Review iGentic Model Reply"
    static let description = IntentDescription(
        "Validate a ChatGPT reply locally and return a non-executing JSON receipt."
    )
    static let supportedModes: IntentModes = .background

    @Parameter(title: "Task ID")
    var taskID: String

    @Parameter(title: "Model Reply")
    var modelReply: String

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let decision = PolicyEngine().decide(
            PolicyRequest(
                privacyMode: .localOnly,
                dataClassification: DataClassification(
                    level: .contextualPrivateData,
                    reason: "Explicit Shortcuts model output reviewed on device."
                ),
                actionRisk: .prepare,
                requestedDelegationTarget: .localDevice
            )
        )
        guard decision.isAllowed, !decision.requiresApproval else {
            throw iGenticDiagnosticsIntentError.policyDenied
        }
        return .result(value: AgentLoopModelHandoff.review(
            taskID: taskID, modelReply: modelReply
        ))
    }
}

@available(iOS 16.0, *)
/// A bundled Siri entry point for a fixed, public example task.
@available(iOS 27.0, *)
struct iGenticChatGPTFollowUpIntent: AppIntent {
    static let title: LocalizedStringResource = "Beispielaufgabe in ChatGPT öffnen"
    static let description = IntentDescription(
        "Öffnet ChatGPT mit einer festen Beispielanfrage zur Prüfung einer leeren Testliste."
    )

    func perform() async throws -> some IntentResult & OpensIntent {
        guard let url = AgentLoopShortcutSetup.chatGPTExampleURL else { throw URLError(.badURL) }
        return .result(opensIntent: OpenURLIntent(url))
    }
}

// Featured shortcuts are installed by iOS with the app (no manual import).
// Keep the catalog small: the other typed App Intents remain available as
// building blocks in the Shortcuts editor for owner-configured AI workflows.
#if !IGENTIC_LOCAL_MLX_PREVIEW
struct iGenticDiagnosticsShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: iGenticRunLocalDiagnosticAgentIntent(),
            phrases: ["Starte den lokalen KI-Agenten mit \(.applicationName)"],
            shortTitle: "iGentic Lokaler KI-Agent",
            systemImageName: "brain"
        )
        AppShortcut(
            intent: iGenticRunLocalStatusLoopIntent(),
            phrases: ["Starte den Status-Loop mit \(.applicationName)"],
            shortTitle: "iGentic Status-Loop",
            systemImageName: "checklist"
        )
        AppShortcut(
            intent: iGenticLocalModelReadinessIntent(),
            phrases: [
                "Check local AI in \(.applicationName)",
                "Check iGentic AI in \(.applicationName)"
            ],
            shortTitle: "Check Local AI",
            systemImageName: "cpu"
        )
        AppShortcut(
            intent: iGenticChatGPTFollowUpIntent(),
            phrases: ["Starte eine ChatGPT Beispielaufgabe mit \(.applicationName)"],
            shortTitle: "ChatGPT-Beispielaufgabe",
            systemImageName: "bubble.left.and.bubble.right"
        )
        AppShortcut(
            intent: iGenticReadOnlyDiagnosticsIntent(),
            phrases: [
                "Check diagnostics in \(.applicationName)",
                "Show diagnostics in \(.applicationName)"
            ],
            shortTitle: "Check Diagnostics",
            systemImageName: "checkmark.shield"
        )
        AppShortcut(
            intent: iGenticDeviceStatusIntent(),
            phrases: [
                "Check iPhone status with \(.applicationName)",
                "Read my battery with \(.applicationName)"
            ],
            shortTitle: "iPhone Status",
            systemImageName: "battery.100percent"
        )
        AppShortcut(
            intent: iGenticPrepareAgentTaskIntent(),
            phrases: [
                "Prepare a task with \(.applicationName)"
            ],
            shortTitle: "Agent Task Preview",
            systemImageName: "checklist"
        )
        AppShortcut(
            intent: iGenticStartAILoopIntent(),
            phrases: ["Start AI loop with \(.applicationName)"],
            shortTitle: "KI-Auftrag starten",
            systemImageName: "bubble.left.and.text.bubble.right"
        )
    }
}

#endif

// Per-launch, one-purpose, privacy-safe device bridge. The host passes a fresh
// UUID nonce to Apple's CoreDevice launch service. Our own view emits a tiny
// receipt only after SwiftUI's onAppear, never from launch's exit status alone.
// This does not authorize general iOS UI control or write any user data.
private struct iGenticNativeBridgeLaunch {
    let action: String
    let nonce: String

    static func parse(_ args: [String]) -> Self? {
        let actions = args.filter { $0.hasPrefix("--igentic-bridge-action=") }
        let nonces = args.filter { $0.hasPrefix("--igentic-bridge-nonce=") }
        guard actions.count == 1, nonces.count == 1 else { return nil }
        let action = String(actions[0].dropFirst("--igentic-bridge-action=".count))
        let nonce = String(nonces[0].dropFirst("--igentic-bridge-nonce=".count))
        guard ["open-diagnostics", "open-discovery"].contains(action),
              let uuid = UUID(uuidString: nonce),
              uuid.uuidString.lowercased() == nonce.lowercased() else { return nil }
        return Self(action: action, nonce: nonce.lowercased())
    }

    func writeObservedReceipt(view: String) {
        let expected = action == "open-discovery" ? "discovery" : "diagnostics"
        guard view == expected else { return }
        // One fixed file; atomic replace, no private content, no token or network.
        let data: [String: Any] = [
            "schema": 1, "nonce": nonce, "action": action,
            "view": view, "status": "observed"
        ]
        guard let directory = FileManager.default.urls(
            for: .documentDirectory, in: .userDomainMask
        ).first,
        let bytes = try? JSONSerialization.data(withJSONObject: data, options: [.sortedKeys])
        else { return }
        try? bytes.write(
            to: directory.appendingPathComponent("igentic-plugin-receipt.json"),
            options: [.atomic, .completeFileProtectionUnlessOpen]
        )
    }
}


// The preview is an in-app navigation gate, never permission. A fresh UUID
// is generated on-device only after the native sheet appears. We store only
// five fixed-schema fields; no URL, prompt, person, token or device ID.
private enum iGenticChatGPTHandoffPreviewReceiptWriter {
    static func writeObserved(route: ChatGPTHandoffRoute) {
        guard let directory = FileManager.default.urls(
            for: .documentDirectory, in: .userDomainMask
        ).first,
        let bytes = try? JSONEncoder().encode(ChatGPTHandoffPreviewReceipt(route: route))
        else { return }
        try? bytes.write(
            to: directory.appendingPathComponent("igentic-chatgpt-preview-receipt.json"),
            options: [.atomic, .completeFileProtectionUnlessOpen]
        )
    }
}
