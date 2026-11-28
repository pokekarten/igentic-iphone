#if os(iOS) && canImport(AVFoundation) && canImport(Speech) && canImport(SwiftUI)
import AVFoundation
import Combine
import Speech
import SwiftUI
import UIKit

/// Deliberately restricted to one user-started, device-local German dictation.
/// No background task, audio file, network API, model gateway or auto-dispatch.
@MainActor
private final class OfflineDictationController: ObservableObject {
    @Published private(set) var transcript = ""
    @Published private(set) var status = "Bereit für lokale deutsche Spracheingabe."
    @Published private(set) var recording = false
    @Published private(set) var starting = false

    private var engine: AVAudioEngine?
    private var speechRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var timeoutTask: Task<Void, Never>?
    private var generation = UUID()
    // Deactivate the shared app audio session only when our own capture
    // actually activated it. Visiting a screen must not disturb other audio.
    private static var captureLease = OfflineAudioCaptureLease()
    private var captureLeaseID: UUID?
    private var audioSessionActivated = false
    private var activationAttempted = false
    private typealias AudioConfiguration = (
        category: AVAudioSession.Category,
        mode: AVAudioSession.Mode,
        options: AVAudioSession.CategoryOptions
    )
    private var previousAudioConfiguration: AudioConfiguration?
    private var captureAudioConfiguration: AudioConfiguration?

    private func configuration(_ session: AVAudioSession) -> AudioConfiguration {
        (session.category, session.mode, session.categoryOptions)
    }

    private func matchesCapture(_ session: AVAudioSession) -> Bool {
        guard let capture = captureAudioConfiguration else { return false }
        let current = configuration(session)
        return current.category == capture.category
            && current.mode == capture.mode
            && current.options == capture.options
    }

    func start() async {
        guard !recording, !starting, !Task.isCancelled,
              UIApplication.shared.applicationState == .active else { return }
        starting = true
        let id = UUID()
        generation = id
        defer { starting = false }

        // This guard MUST precede microphone authorization. Never let the
        // Speech framework use a network recognizer as a "helpful" fallback.
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "de-DE")),
              recognizer.supportsOnDeviceRecognition, recognizer.isAvailable else {
            status = "Deutsche Offline-Spracherkennung auf diesem Gerät derzeit nicht verfügbar."
            return
        }

        let permission = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { value in
                continuation.resume(returning: value)
            }
        }
        guard generation == id, !Task.isCancelled else { return }
        guard permission == .authorized else {
            status = "Spracherkennung nicht freigegeben."
            return
        }

        let microphoneAllowed = await AVAudioApplication.requestRecordPermission()
        guard OfflineDictationGate.mayActivateCapture(
            isCurrentAttempt: generation == id,
            cancelled: Task.isCancelled,
            foregroundActive: UIApplication.shared.applicationState == .active
        ) else { return }
        guard microphoneAllowed else {
            status = "Mikrofon nicht freigegeben."
            return
        }
        // Even after permission prompts, read the live support flags again.
        // The deterministic policy never treats a permitted *network* model
        // as an acceptable fallback for the native offline microphone.
        let admission = OfflineDictationGate.decide(
            supportsOnDevice: recognizer.supportsOnDeviceRecognition,
            recognizerAvailable: recognizer.isAvailable,
            speechAuthorized: permission == .authorized,
            microphoneAuthorized: microphoneAllowed,
            busy: recording
        )
        guard admission == .admitted else {
            status = "Offline-Spracherkennung inzwischen nicht verfügbar."
            return
        }

        guard Self.captureLease.acquire(id) else {
            status = Self.captureLease.quarantined
                ? "Audio-Session-Zustand unklar. Bitte App vollständig neu starten."
                : "Eine andere lokale Aufnahme verwendet die Audio-Session."
            return
        }
        captureLeaseID = id

        let session = AVAudioSession.sharedInstance()
        let newEngine = AVAudioEngine()
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        transcript = ""
        status = "Mikrofon wird gestartet."
        do {
            previousAudioConfiguration = configuration(session)
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            captureAudioConfiguration = configuration(session)
            activationAttempted = true
            try session.setActive(true)
            audioSessionActivated = true
            captureAudioConfiguration = configuration(session)
            let input = newEngine.inputNode
            let format = input.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else {
                throw OfflineDictationError.audioFormatUnavailable
            }

            // Capture only to memory, never write an audio recording.
            recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
                let words = result?.bestTranscription.formattedString ?? ""
                let isFinal = result?.isFinal ?? false
                let failed = error != nil
                Task { @MainActor [weak self] in
                    self?.receive(words: words, isFinal: isFinal, failed: failed, for: id)
                }
            }
            speechRequest = request
            input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
                request.append(buffer)
            }
            engine = newEngine
            try newEngine.start()
            guard generation == id else {
                stop()
                return
            }
            recording = true
            status = "Lokale Aufnahme läuft – maximal 30 Sekunden."
            timeoutTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(30))
                guard !Task.isCancelled else { return }
                self?.stop()
            }
        } catch {
            if stop() {
                status = "Lokale Aufnahme nicht gestartet. Bitte Mikrofon und Offline-Sprachpaket prüfen."
            }
        }
    }

    private func receive(words: String, isFinal: Bool, failed: Bool, for id: UUID) {
        guard id == generation, recording else { return }
        transcript = String(words.prefix(3_000))
        if failed || isFinal {
            if stop() {
                status = failed ? "Spracherkennung beendet oder fehlgeschlagen." : "Lokale Transkription abgeschlossen."
            }
        }
    }

    /// Scene backgrounding does not necessarily remove a navigation view.
    /// Stop the microphone even if the view is still retained in the stack.
    /// Do not deactivate an unrelated idle audio session.
    func stopOnBackground() {
        guard OfflineDictationGate.requiresStop(
            recording: recording,
            starting: starting,
            hasEngine: engine != nil,
            hasRecognitionTask: recognitionTask != nil,
            hasRequest: speechRequest != nil,
            ownsAudioSession: audioSessionActivated || captureLeaseID != nil
        ) else { return }
        if stop() {
            status = "Aufnahme bei Unterbrechung der App beendet."
        }
    }

    /// Returns false if the microphone was stopped but shared-session cleanup
    /// was skipped or failed. Callers must not overwrite that warning.
    @discardableResult
    func stop() -> Bool {
        // A view dismissal, idle stop button or SwiftUI navigation can occur
        // without our microphone ever having been started.
        guard OfflineDictationGate.requiresStop(
            recording: recording,
            starting: starting,
            hasEngine: engine != nil,
            hasRecognitionTask: recognitionTask != nil,
            hasRequest: speechRequest != nil,
            ownsAudioSession: audioSessionActivated || captureLeaseID != nil
        ) else { return true }
        // Invalidate late recognition callbacks, including post-stop final text.
        generation = UUID()
        timeoutTask?.cancel()
        timeoutTask = nil
        if let engine {
            if engine.isRunning { engine.stop() }
            engine.inputNode.removeTap(onBus: 0)
        }
        speechRequest?.endAudio()
        recognitionTask?.cancel()
        recognitionTask = nil
        speechRequest = nil
        engine = nil
        recording = false
        // The pending authorization continuation still owns the startup slot.
        // Only start()'s defer releases it; never allow overlapping prompts.
        // Permission cancellation does not own or modify the audio session.
        guard let leaseID = captureLeaseID else {
            status = transcript.isEmpty ? "Aufnahme beendet – kein Text erkannt." : "Aufnahme beendet. Text kann kopiert werden."
            return true
        }
        var cleanupConfirmed = false
        defer {
            Self.captureLease.release(leaseID, cleanupConfirmed: cleanupConfirmed)
            captureLeaseID = nil
            audioSessionActivated = false
            activationAttempted = false
            previousAudioConfiguration = nil
            captureAudioConfiguration = nil
        }
        guard Self.captureLease.owns(leaseID) else {
            status = "Aufnahme beendet. Audio-Session gehört nicht mehr dieser Aufnahme."
            return false
        }
        guard previousAudioConfiguration == nil || captureAudioConfiguration != nil else {
            status = "Aufnahme beendet. Änderung der Audio-Session nicht bestätigt; bitte App neu starten."
            return false
        }
        let session = AVAudioSession.sharedInstance()
        let current = configuration(session)
        let capture = captureAudioConfiguration
        let decision = OfflineDictationGate.audioCleanup(
            hasCaptureConfiguration: capture != nil,
            activated: audioSessionActivated,
            categoryMatches: capture.map { $0.category == current.category } ?? false,
            modeMatches: capture.map { $0.mode == current.mode } ?? false,
            optionsMatch: capture.map { $0.options == current.options } ?? false
        )
        do {
            switch decision {
            case .none:
                break
            case .ownershipUncertain:
                status = "Aufnahme beendet. Audio-Session geändert; keine weitere Audio-Änderung vorgenommen."
                return false
            case .restoreOnly, .deactivateAndRestore:
                if decision == .deactivateAndRestore {
                    try session.setActive(false, options: .notifyOthersOnDeactivation)
                }
                // Recheck before restoring; never overwrite another configuration.
                guard matchesCapture(session), let previous = previousAudioConfiguration else {
                    status = "Aufnahme beendet. Wiederherstellung der Audio-Session nicht bestätigt."
                    return false
                }
                try session.setCategory(previous.category, mode: previous.mode, options: previous.options)
                let restored = configuration(session)
                guard restored.category == previous.category,
                      restored.mode == previous.mode,
                      restored.options == previous.options else {
                    status = "Aufnahme beendet. Wiederherstellung der Audio-Session nicht bestätigt."
                    return false
                }
            }
        } catch {
            status = "Aufnahme beendet. Audio-Session-Bereinigung fehlgeschlagen; kein automatischer Neuversuch."
            return false
        }
        // A failed activation has no confirmed active-state receipt, even
        // when category restoration succeeded. Never auto-retry capture.
        guard !activationAttempted || audioSessionActivated else {
            status = "Aufnahme beendet. Audio-Aktivierung nicht bestätigt; bitte App neu starten."
            return false
        }
        cleanupConfirmed = true
        status = transcript.isEmpty ? "Aufnahme beendet – kein Text erkannt." : "Aufnahme beendet. Text kann kopiert werden."
        return true
    }

    func leaveView() {
        stop()
        transcript = ""
    }

    private enum OfflineDictationError: Error {
        case audioFormatUnavailable
    }
}

public struct OfflineDictationView: View {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var dictation = OfflineDictationController()
    @State private var startupTask: Task<Void, Never>?
    public init() {}

    public var body: some View {
        Form {
            Section("Lokale Spracheingabe") {
                Text(dictation.status)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("igentic-dictation-status")

                HStack {
                    Button(dictation.starting ? "Wird gestartet …" : "Aufnahme starten") {
                        guard scenePhase == .active, startupTask == nil else { return }
                        startupTask = Task { @MainActor in
                            defer { startupTask = nil }
                            await dictation.start()
                        }
                    }
                    .disabled(startupTask != nil || dictation.starting || dictation.recording || scenePhase != .active)
                    .accessibilityIdentifier("igentic-dictation-start")

                    Button("Stoppen") { startupTask?.cancel(); dictation.stop() }
                        .disabled(startupTask == nil && !dictation.recording && !dictation.starting)
                        .accessibilityIdentifier("igentic-dictation-stop")
                }
                ScrollView {
                    Text(dictation.transcript.isEmpty ? "Noch kein Text erkannt." : dictation.transcript)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
                .frame(minHeight: 110)
                .accessibilityIdentifier("igentic-dictation-result")
                Button("Text kopieren") {
                    UIPasteboard.general.setItems([["public.utf8-plain-text": dictation.transcript]],
                                                      options: [.localOnly: true])
                }
                .disabled(dictation.transcript.isEmpty)
                .accessibilityIdentifier("igentic-dictation-copy")
            }
            Section("Datenschutz und Grenzen") {
                Text("Nur nach Tippen wird das Mikrofon verwendet. Erkennung ist auf Deutsch (de-DE) und auf das Gerät beschränkt; keine Cloud-Ausweichroute. Wenn kein Offline-Sprachpaket verfügbar ist, bleibt die Aufnahme aus.")
                Text("Die Aufnahme endet nach spätestens 30 Sekunden oder beim Verlassen der Ansicht. Audio wird nicht als Datei gespeichert. Der Text bleibt bis zum Verlassen der Ansicht im Arbeitsspeicher; Kopieren ist eine bewusste Aktion.")
            }
            .font(.footnote)
        }
        .navigationTitle("Sprache offline")
        .onDisappear { startupTask?.cancel(); dictation.leaveView() }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)
            .receive(on: RunLoop.main)) { notice in
            if let raw = notice.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
               AVAudioSession.InterruptionType(rawValue: raw) == .began {
                startupTask?.cancel()
                dictation.stopOnBackground()
            }
        }
        .onChange(of: scenePhase) { _, next in
            // Permission alerts can temporarily set .inactive; don't abort
            // a pending consent flow. But a recording must stop immediately
            // on inactivity (lock/Control Center), before backgrounding.
            if next == .background || (next == .inactive && dictation.recording) {
                startupTask?.cancel()
                dictation.stopOnBackground()
            }
        }
    }
}
#endif
