#if os(iOS) && canImport(SwiftUI) && canImport(UniformTypeIdentifiers)
import AgentCore
import SwiftUI
import UniformTypeIdentifiers

/// Explicit Files import, not a downloader or inference provider.
@MainActor
struct LocalModelCenterView: View {
    @State private var choosing = false
    @State private var job: Task<Void, Never>?
    @State private var generation = UUID()
    @State private var message = "Noch keine lokale Prüfung."
    @Environment(\.scenePhase) private var scenePhase
    private let store = LocalModelArtifactStore()

    var body: some View {
        Form {
            Section("Native Grundfunktionen") {
                Text("Gerätestatus, lokale Notizen und modellfreie Dokumentenaufträge benötigen kein Sprachmodell.")
                Text("Apple Foundation Models: " + OnDeviceModelReadiness.code(for: AppleFoundationModelsRuntime().availability))
            }
            Section("Qwen3 0.6B – lokales Artefakt") {
                Text(PinnedMLXSnapshot.modelID).font(.footnote)
                Text("Modellgröße: " + ByteCountFormatter.string(fromByteCount: LocalModelArtifactStore.requiredQwenBytes, countStyle: .file))
                Text("Wähle einen bereits vollständig verfügbaren Modellordner aus Dateien. Es gibt keinen Download durch iGentic. Dateianbieter können selbst Inhalte nachladen. Vorhandene Modelle werden nicht ersetzt.")
                    .font(.footnote)
                Button("Lokalen Modellordner auswählen") { choosing = true }
                    .accessibilityIdentifier("igentic-model-center-import")
                    .disabled(job != nil || scenePhase != .active)
                Button("Installiertes Artefakt erneut prüfen") { start(source: nil) }
                    .accessibilityIdentifier("igentic-model-center-verify")
                    .disabled(job != nil || scenePhase != .active)
                if job != nil {
                    ProgressView("Lokale Dateiprüfung läuft")
                    Button("Abbrechen") { stop() }
                }
                Text(message).accessibilityIdentifier("igentic-model-center-status")
                Text("Eine erfolgreiche Byteprüfung bedeutet nicht, dass die Haupt-App das Modell bereits ausführen kann. Der MLX-Laufzeitadapter und die Aufgabenqualifikation stehen noch aus.")
                    .font(.caption)
            }
        }
        .navigationTitle("Lokale Modelle")
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.folder]) { result in
            guard job == nil, scenePhase == .active else { return }
            switch result {
            case .success(let url): start(source: url)
            case .failure: message = "Kein Modellordner übernommen."
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { stop() }
        }
        .onDisappear { stop() }
    }

    private func start(source: URL?) {
        guard job == nil, scenePhase == .active else { return }
        let token = UUID()
        generation = token
        message = "Prüfung läuft."
        let artifactStore = store
        job = Task { @MainActor in
            defer { job = nil }
            let worker = Task.detached(priority: .utility) { () throws -> PinnedMLXSnapshot.Receipt in
                try Task.checkCancellation()
                if let source {
                    guard source.startAccessingSecurityScopedResource() else { throw LocalModelArtifactStore.Failure.invalidSource }
                    defer { source.stopAccessingSecurityScopedResource() }
                    return try artifactStore.importQwen(from: source)
                }
                return try artifactStore.verifyInstalledQwen()
            }
            do {
                let receipt = try await withTaskCancellationHandler {
                    try await worker.value
                } onCancel: { worker.cancel() }
                guard !Task.isCancelled, generation == token, scenePhase == .active else { return }
                message = "Byteprüfung erfolgreich: \(receipt.fileCount) Dateien. Inferenz nicht freigegeben."
            } catch {
                guard !Task.isCancelled, generation == token, scenePhase == .active else { return }
                if (error as? LocalModelArtifactStore.Failure) == .alreadyPresent {
                    message = "Ziel existiert. Bitte erneut prüfen; nichts wurde ersetzt."
                } else if (error as? LocalModelArtifactStore.Failure) == .missing {
                    message = "Kein Modell im App-Speicher vorhanden."
                } else {
                    message = "Übernahme oder Prüfung fehlgeschlagen. Keine neue Modellfreigabe."
                }
            }
        }
    }

    private func stop() {
        guard job != nil else { return }
        generation = UUID()
        job?.cancel()
        message = "Prüfung unterbrochen. Bitte gespeicherten Zustand erneut prüfen."
    }
}
#endif
