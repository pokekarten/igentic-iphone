import Foundation

/// Package-owned dispatch for trusted, synchronous, read-only adapters.
/// Registration is a host-code decision, not a model capability. The adapter
/// must perform only reads and include all releasable content in releaseText;
/// this is a policy boundary, not an operating-system sandbox.
package struct LocalReadToolExecutor<Output> {
    package enum Failure: Error, Equatable {
        case invalidBinding, unavailable, policyDenied, outputTooLarge
    }

    package struct Binding {
        let intent: TaskIntent
        let definition: ToolDefinition
        let invoke: (String) throws -> Output
        let releaseText: (Output) -> String

        package init(intent: TaskIntent, definition: ToolDefinition,
                     invoke: @escaping (String) throws -> Output,
                     releaseText: @escaping (Output) -> String) {
            self.intent = intent
            self.definition = definition
            self.invoke = invoke
            self.releaseText = releaseText
        }
    }

    private let bindings: [TaskIntent: Binding]
    private let registry: ToolRegistry
    private let maximumOutputBytes: Int

    package init(bindings: [Binding], maximumOutputBytes: Int = 8192) throws {
        guard (1...8192).contains(maximumOutputBytes) else { throw Failure.invalidBinding }
        var indexed: [TaskIntent: Binding] = [:]
        let registry = ToolRegistry()
        for binding in bindings {
            guard binding.intent == .findFile || binding.intent == .summarizeNote,
                  binding.definition.name == binding.intent.rawValue,
                  binding.definition.actionRisk == .read,
                  indexed[binding.intent] == nil,
                  registry.register(binding.definition) == .registered else { throw Failure.invalidBinding }
            indexed[binding.intent] = binding
        }
        self.bindings = indexed
        self.registry = registry
        self.maximumOutputBytes = maximumOutputBytes
    }

    package func execute(_ task: TaskRequest, audit: AuditLog) throws -> Output {
        try Task.checkCancellation()
        guard task.actionRisk == .read, task.requestedDelegationTarget == .localDevice else {
            throw Failure.policyDenied
        }
        guard let binding = bindings[task.intent] else { throw Failure.unavailable }
        let kernel = AgentKernel(auditLog: audit, toolRegistry: registry)
        let response = kernel.handle(task, privacyMode: .localOnly)
        guard response.policyDecision.isAllowed, !response.policyDecision.requiresApproval,
              response.approvalStatus == .notRequired,
              case .localTool(let name, _) = response.route, name == binding.definition.name else {
            throw Failure.policyDenied
        }
        try Task.checkCancellation()
        let output = try binding.invoke(task.userText)
        try Task.checkCancellation()
        let text = binding.releaseText(output)
        guard text.utf8.count <= maximumOutputBytes else { throw Failure.outputTooLarge }
        let input = SensitiveDataDetector().detect(in: task.userText)
        let floor = max(task.dataClassification.level, binding.definition.requiredDataLevel,
                        input.suggestedDataClassification.level)
        let detection = SensitiveDataDetector().detect(in: text)
        let classification = DataClassification.effectiveClassification(
            baseClassification: .init(level: floor, reason: "Local read output"), detectorResult: detection)
        let release = PolicyEngine().decide(.init(privacyMode: .localOnly,
            dataClassification: classification, actionRisk: .read, requestedDelegationTarget: .localDevice,
            sensitiveDataFindings: detection.findings))
        audit.record(.init(type: release.isAllowed && !release.requiresApproval ? .policyDecision : .blocked,
            message: "Local read output policy checked.", dataSensitivity: classification.level))
        guard release.isAllowed, !release.requiresApproval else { throw Failure.policyDenied }
        try Task.checkCancellation()
        return output
    }
}
