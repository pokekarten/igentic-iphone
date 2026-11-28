public enum LocalModelExecutionKind: String, CaseIterable, Sendable {
    case system
    case local
    case delegated
}

public enum LocalModelCapability: String, CaseIterable, Hashable, Sendable {
    case textGeneration
    case structuredProposal
    case summarization
    case classification
}

public enum LocalModelContextBudgetClass: String, CaseIterable, Comparable, Sendable {
    case compact
    case standard
    case extended

    private var rank: Int {
        switch self {
        case .compact: 0
        case .standard: 1
        case .extended: 2
        }
    }

    public static func < (lhs: LocalModelContextBudgetClass, rhs: LocalModelContextBudgetClass) -> Bool {
        lhs.rank < rhs.rank
    }
}

public enum LocalModelRuntimeUnavailabilityReason: String, Equatable, Sendable {
    case notConfigured
    case disabledByPolicy
    case unsupportedPlatform
    case deviceNotEligible
    case appleIntelligenceNotEnabled
    case modelNotReady
    case unsupportedLocale
    case unknownSystemCondition
}

public enum LocalModelRuntimeAvailability: Equatable, Sendable {
    case available
    case unavailable(LocalModelRuntimeUnavailabilityReason)
}

public struct LocalModelRuntimeDescriptor: Equatable, Sendable {
    public let identifier: String
    public let modelFamily: String
    public let executionKind: LocalModelExecutionKind
    public let supportedCapabilities: Set<LocalModelCapability>
    public let maximumDataSensitivity: DataSensitivityLevel
    public let contextBudgetClass: LocalModelContextBudgetClass
    public let memoryBudgetClass: RuntimeMemoryClass

    public init(
        identifier: String,
        modelFamily: String,
        executionKind: LocalModelExecutionKind,
        supportedCapabilities: Set<LocalModelCapability>,
        maximumDataSensitivity: DataSensitivityLevel,
        contextBudgetClass: LocalModelContextBudgetClass,
        memoryBudgetClass: RuntimeMemoryClass
    ) {
        self.identifier = identifier
        self.modelFamily = modelFamily
        self.executionKind = executionKind
        self.supportedCapabilities = supportedCapabilities
        self.maximumDataSensitivity = maximumDataSensitivity
        self.contextBudgetClass = contextBudgetClass
        self.memoryBudgetClass = memoryBudgetClass
    }
}

public struct LocalModelRequest: Equatable, Sendable {
    public let capability: LocalModelCapability
    public let dataSensitivity: DataSensitivityLevel
    public let allowedExecutionKinds: Set<LocalModelExecutionKind>
    public let minimumContextBudgetClass: LocalModelContextBudgetClass

    public init(
        capability: LocalModelCapability,
        dataSensitivity: DataSensitivityLevel,
        allowedExecutionKinds: Set<LocalModelExecutionKind> = [.system, .local],
        minimumContextBudgetClass: LocalModelContextBudgetClass = .compact
    ) {
        self.capability = capability
        self.dataSensitivity = dataSensitivity
        self.allowedExecutionKinds = allowedExecutionKinds
        self.minimumContextBudgetClass = minimumContextBudgetClass
    }
}

public enum LocalModelRequestRejectionReason: Equatable, Sendable {
    case runtimeUnavailable(LocalModelRuntimeUnavailabilityReason)
    case executionKindNotAllowed(actual: LocalModelExecutionKind)
    case unsupportedCapability(LocalModelCapability)
    case insufficientContextBudget(requested: LocalModelContextBudgetClass, available: LocalModelContextBudgetClass)
    case dataSensitivityExceedsCeiling(
        requested: DataSensitivityLevel,
        maximum: DataSensitivityLevel
    )
}

public enum LocalModelRequestDecision: Equatable, Sendable {
    case accepted
    case rejected(LocalModelRequestRejectionReason)

    public var isAccepted: Bool {
        self == .accepted
    }
}

public protocol LocalModelRuntime: Sendable {
    var descriptor: LocalModelRuntimeDescriptor { get }
    var availability: LocalModelRuntimeAvailability { get }
}

public extension LocalModelRuntime {
    func assess(_ request: LocalModelRequest) -> LocalModelRequestDecision {
        if case let .unavailable(reason) = availability {
            return .rejected(.runtimeUnavailable(reason))
        }

        guard request.allowedExecutionKinds.contains(descriptor.executionKind) else {
            return .rejected(.executionKindNotAllowed(actual: descriptor.executionKind))
        }

        guard descriptor.supportedCapabilities.contains(request.capability) else {
            return .rejected(.unsupportedCapability(request.capability))
        }

        guard request.dataSensitivity <= descriptor.maximumDataSensitivity else {
            return .rejected(
                .dataSensitivityExceedsCeiling(
                    requested: request.dataSensitivity,
                    maximum: descriptor.maximumDataSensitivity
                )
            )
        }

        guard descriptor.contextBudgetClass >= request.minimumContextBudgetClass else {
            return .rejected(.insufficientContextBudget(requested: request.minimumContextBudgetClass,
                available: descriptor.contextBudgetClass))
        }

        return .accepted
    }
}
