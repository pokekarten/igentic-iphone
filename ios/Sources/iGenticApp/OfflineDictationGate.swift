import Foundation

/// Process-local cooperative lease for the app's dictation controllers.
/// An unverified teardown blocks another capture until the process restarts.
struct OfflineAudioCaptureLease {
    private(set) var owner: UUID?
    private(set) var quarantined = false

    mutating func acquire(_ token: UUID) -> Bool {
        guard owner == nil, !quarantined else { return false }
        owner = token
        return true
    }

    func owns(_ token: UUID) -> Bool {
        owner == token
    }

    @discardableResult
    mutating func release(_ token: UUID, cleanupConfirmed: Bool) -> Bool {
        guard owns(token) else { return false }
        owner = nil
        if !cleanupConfirmed { quarantined = true }
        return true
    }
}

/// Deterministic, cross-platform admission policy for native microphone input.
/// Neither a model, a Shortcut nor an MCP caller can override this gate.
public enum OfflineDictationGateDecision: String, Equatable, Sendable {
    case admitted
    case alreadyBusy
    case offlineRecognizerUnavailable
    case speechPermissionDenied
    case microphonePermissionDenied
}

public enum OfflineAudioCleanupDecision: Equatable, Sendable {
    case none
    case ownershipUncertain
    case restoreOnly
    case deactivateAndRestore
}

public enum OfflineDictationGate {
    /// A remembered activation is not enough to mutate the process-wide session.
    /// The complete observed capture configuration must still match.
    public static func audioCleanup(
        hasCaptureConfiguration: Bool,
        activated: Bool,
        categoryMatches: Bool,
        modeMatches: Bool,
        optionsMatch: Bool
    ) -> OfflineAudioCleanupDecision {
        guard hasCaptureConfiguration else {
            return activated ? .ownershipUncertain : .none
        }
        guard categoryMatches, modeMatches, optionsMatch else {
            return .ownershipUncertain
        }
        return activated ? .deactivateAndRestore : .restoreOnly
    }

    /// Avoid mutating the shared AVAudioSession when this dictation view has
    /// never owned a microphone session. A pending permission request must
    /// still be cancellable without activating an unrelated audio session.
    public static func requiresStop(
        recording: Bool,
        starting: Bool,
        hasEngine: Bool,
        hasRecognitionTask: Bool,
        hasRequest: Bool,
        ownsAudioSession: Bool
    ) -> Bool {
        recording || starting || hasEngine || hasRecognitionTask || hasRequest || ownsAudioSession
    }

    /// Check again after async system consent; an obsolete permission result
    /// must not activate a microphone in an inactive application.
    public static func mayActivateCapture(
        isCurrentAttempt: Bool,
        cancelled: Bool,
        foregroundActive: Bool
    ) -> Bool {
        isCurrentAttempt && !cancelled && foregroundActive
    }

    public static func decide(
        supportsOnDevice: Bool,
        recognizerAvailable: Bool,
        speechAuthorized: Bool,
        microphoneAuthorized: Bool,
        busy: Bool
    ) -> OfflineDictationGateDecision {
        if busy { return .alreadyBusy }
        if !supportsOnDevice || !recognizerAvailable { return .offlineRecognizerUnavailable }
        if !speechAuthorized { return .speechPermissionDenied }
        if !microphoneAuthorized { return .microphonePermissionDenied }
        return .admitted
    }
}
