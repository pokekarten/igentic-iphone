import Foundation
import AgentCore
import MLXLLM
import MLXLMCommon

extension MLXProbe {
    private enum MixedProbeFailure: Error { case resources }

    /// Owner-started, fixed synthetic qualification sample. No real user
    /// prompts, workspace reads, tool execution, automatic qualification or fallback.
    @MainActor
    public static func runInstalledQwenDecisionProbe() async throws -> String {
        try await LocalModelArtifactStore().withVerifiedQwenForInference { directory, receipt in
            try Task.checkCancellation()
            guard !ProcessInfo.processInfo.isLowPowerModeEnabled,
                  LargeModelPreflight.canLoad(weightBytes: UInt64(receipt.totalBytes)) else { throw MixedProbeFailure.resources }
            let model = try await LLMModelFactory.shared.loadContainer(from: directory, using: LabLocalTokenizerLoader())
            let fixtures = try MixedDecisionWire.fixtures()
            var accepted = 0, correct = 0
            for (request, expected) in fixtures {
                try Task.checkCancellation()
                guard !ProcessInfo.processInfo.isLowPowerModeEnabled, LargeModelPreflight.canContinue() else { throw MixedProbeFailure.resources }
                let session = ChatSession(model, instructions: request.instructions,
                    generateParameters: .init(maxTokens: MixedDecisionWire.maximumTokens, temperature: 0), additionalContext: ["enable_thinking": false])
                var text = "", invalid = false
                var completion: GenerateCompletionInfo?
                for try await event in session.streamDetails(to: request.prompt) {
                    try Task.checkCancellation()
                    guard !ProcessInfo.processInfo.isLowPowerModeEnabled, LargeModelPreflight.canContinue() else { throw MixedProbeFailure.resources }
                    switch event {
                    case .chunk(let chunk):
                        if text.utf8.count + chunk.utf8.count <= MixedDecisionWire.maximumReplyBytes { text += chunk } else { invalid = true }
                    case .info(let info):
                        if completion != nil { invalid = true }; completion = info
                    default: invalid = true
                    }
                }
                try Task.checkCancellation()
                guard !ProcessInfo.processInfo.isLowPowerModeEnabled, LargeModelPreflight.canContinue() else { throw MixedProbeFailure.resources }
                if !invalid, let completion, case .stop = completion.stopReason,
                   let choice = try? MixedDecisionWire.decode(.init(text: text, generatedTokens: completion.generationTokenCount, endedNaturally: true), for: request) {
                    accepted += 1
                    if choice == expected { correct += 1 }
                }
            }
            return "Qwen: Format \(accepted)/\(fixtures.count), erwartete Entscheidung \(correct)/\(fixtures.count). Nur synthetische Stichprobe; keine automatische Modellfreigabe."
        }
    }
}
