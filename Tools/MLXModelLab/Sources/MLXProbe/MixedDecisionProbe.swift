import Foundation
import AgentCore
import MLXLLM
import MLXLMCommon

extension MLXProbe {
    private enum MixedProbeFailure: Error { case resources }

    // Diagnostic only. Never recovers a rejected response or emits model text.
    private static func rejectedWireShape(_ text: String, tokens: Int) -> String {
        if tokens <= 0 { return "zero-tokens" }
        if tokens >= MixedDecisionWire.maximumTokens { return "token-limit" }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "empty" }
        if trimmed.contains("<think>") || trimmed.contains("</think>") { return "thinking-marker" }
        if trimmed.hasPrefix("```") { return "markdown" }
        guard trimmed.first == "{" else { return "non-object-prefix" }
        guard trimmed.last == "}" else { return "non-object-suffix" }
        return "object-contract"
    }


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
            var streamRejected = 0, missingCompletion = 0, nonNaturalStop = 0, wireRejected = 0
            var rejectedShapes: [String: Int] = [:]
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
                guard !invalid else { streamRejected += 1; continue }
                guard let completion else { missingCompletion += 1; continue }
                guard case .stop = completion.stopReason else { nonNaturalStop += 1; continue }
                guard let choice = try? MixedDecisionWire.decode(
                    .init(text: text, generatedTokens: completion.generationTokenCount, endedNaturally: true),
                    for: request
                ) else {
                    wireRejected += 1
                    rejectedShapes[rejectedWireShape(text, tokens: completion.generationTokenCount), default: 0] += 1
                    continue
                }
                accepted += 1
                if choice == expected { correct += 1 }
            }
            let shapes = rejectedShapes.keys.sorted().map { "\($0)=\(rejectedShapes[$0, default: 0])" }.joined(separator: ",")
            return "Qwen: Format \(accepted)/\(fixtures.count), erwartete Entscheidung \(correct)/\(fixtures.count). Ablehnungen: Stream \(streamRejected), Abschluss fehlt \(missingCompletion), vorzeitiges Ende \(nonNaturalStop), Antwortvertrag \(wireRejected). Kategorien: \(shapes). Nur synthetische Stichprobe; keine automatische Modellfreigabe."
        }
    }
}
