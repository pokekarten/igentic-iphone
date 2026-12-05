#if os(iOS) && canImport(SwiftUI) && canImport(UniformTypeIdentifiers)
import AgentCore
import SwiftUI
import UniformTypeIdentifiers

/// A trusted app host may inject one fixed read-only diagnostic runner.
/// The base app supplies nil and has no MLX package dependency.
public struct LocalQwenDiagnosticRunner: Sendable {
    public let run: @MainActor @Sendable () async throws -> AgentLoopDiagnosticReport
    public let decisionProbe: (@MainActor @Sendable () async throws -> String)?
    public init(run: @escaping @MainActor @Sendable () async throws -> AgentLoopDiagnosticReport,
                decisionProbe: (@MainActor @Sendable () async throws -> String)? = nil) {
        self.run = run; self.decisionProbe = decisionProbe
    }
}

private struct LocalQwenDiagnosticRunnerKey: EnvironmentKey {
    static let defaultValue: LocalQwenDiagnosticRunner? = nil
}

extension EnvironmentValues {
    fileprivate var localQwenDiagnosticRunner: LocalQwenDiagnosticRunner? {
        get { self[LocalQwenDiagnosticRunnerKey.self] }
        set { self[LocalQwenDiagnosticRunnerKey.self] = newValue }
    }
}

public extension View {
    func localQwenDiagnosticRunner(_ runner: LocalQwenDiagnosticRunner) -> some View {
        environment(\.localQwenDiagnosticRunner, runner)
    }
}

/// Explicit Files import and optional owner-started diagnostic preview.
@MainActor
struct LocalModelCenterView: View {
    @State private var choosing = false
    @State private var selectedPin: LocalModelMigrationCatalog.Pin = .qwen3
    @State private var importPin: LocalModelMigrationCatalog.Pin = .qwen3
    @State private var job: Task<Void, Never>?
    @State private var generation = UUID()
    @State private var message = "Noch keine lokale Prüfung."
    @State private var capacityMessage: String?
    @State private var inventory: [LocalModelArtifactStore.InventoryEntry]?
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.localQwenDiagnosticRunner) private var diagnosticRunner
    @State private var diagnosticReport: String?
    @State private var diagnosticActive = false
    private let store = LocalModelArtifactStore()

    var body: some View {
        Form {
            Section("Native Grundfunktionen") {
                Text("Gerätestatus, lokale Notizen und modellfreie Dokumentenaufträge benötigen kein Sprachmodell.")
                Text("Apple Foundation Models: " + OnDeviceModelReadiness.code(for: AppleFoundationModelsRuntime().availability))
            }
            Section("Lokale Modellartefakte") {
                Picker("Modell", selection: $selectedPin) {
                    ForEach(LocalModelMigrationCatalog.Pin.allCases, id: \.self) { pin in
                        Text(pin.rawValue).tag(pin)
                    }
                }
                .accessibilityIdentifier("igentic-model-center-pin")
                .disabled(job != nil || choosing || scenePhase != .active)
                .onChange(of: selectedPin) { _, _ in
                    message = "Noch keine lokale Prüfung für diese Auswahl."
                    capacityMessage = nil
                    diagnosticReport = nil
                }
                Text(selectedPin.descriptor.modelID).font(.footnote)
                Text("Modellgröße: " + ByteCountFormatter.string(fromByteCount: selectedPin.descriptor.totalBytes, countStyle: .file))
                if selectedPin.descriptor.scope == .researchOnly {
                    Text("Nur Forschungsarchiv: keine produktive Modellfreigabe und keine Inferenz aus diesem Import.").font(.caption)
                }
                Text("Wähle einen bereits vollständig verfügbaren Modellordner aus Dateien. Es gibt keinen Download durch iGentic. Dateianbieter können selbst Inhalte nachladen. Vorhandene Modelle werden nicht ersetzt.")
                    .font(.footnote)
                Button("Freien Speicher für Import prüfen") { checkImportCapacity() }
                    .accessibilityIdentifier("igentic-model-center-capacity")
                    .disabled(job != nil || scenePhase != .active)
                if let capacityMessage {
                    Text(capacityMessage).font(.footnote)
                        .accessibilityIdentifier("igentic-model-center-capacity-status")
                }
                Button("Lokalen Modellordner auswählen") { importPin = selectedPin; choosing = true }
                    .accessibilityIdentifier("igentic-model-center-import")
                    .disabled(job != nil || scenePhase != .active)
                Button("Installiertes Artefakt erneut prüfen") { start(source: nil, pin: selectedPin) }
                    .accessibilityIdentifier("igentic-model-center-verify")
                    .disabled(job != nil || scenePhase != .active)
                if job != nil {
                    ProgressView(diagnosticActive ? "Lokale Modell-Diagnose läuft" : "Lokale Dateiprüfung läuft")
                    Button("Abbrechen") { stop() }
                }
                Text(message).accessibilityIdentifier("igentic-model-center-status")
                Text("Eine erfolgreiche Byteprüfung allein ist keine Aufgabenqualifikation.")
                    .font(.caption)
            }
            Section("Modellbestand") {
                Text("Prüft alle bekannten Modellrevisionen im App-Speicher. Je nach Bestand kann das mehrere Gigabyte lesen. Keine automatische Prüfung oder Inferenz.").font(.caption)
                Button("Gesamten Modellbestand prüfen") { startInventory() }
                    .accessibilityIdentifier("igentic-model-center-inventory")
                    .disabled(job != nil || choosing || scenePhase != .active)
                if let inventory {
                    Text("Bytegeprüft: \(inventory.filter { $0.status == .verifiedBytes }.count) von \(inventory.count). Momentaufnahme, keine Modellfreigabe.")
                    ForEach(inventory, id: \.model.key) { entry in
                        HStack {
                            Text(entry.model.key.rawValue)
                            Spacer()
                            Text(inventoryLabel(entry.status)).font(.caption)
                        }
                    }
                }
            }
            Section("Experimentelle lokale Inferenz") {
                Text("Beide Modelle verwenden denselben begrenzten nativen Diagnoseauftrag. Kein Cloud-Fallback.").font(.caption)
                Button("Apple Foundation Models lokal testen") {
                    startDiagnostic(label: "Apple Foundation Models", runner: .init(run: {
                        try await AgentLoopLocalDiagnosticWorkflow.runJournaledOnDevice(goal: .extended)
                    }))
                }
                .accessibilityIdentifier("igentic-model-center-apple-diagnose")
                .disabled(job != nil || scenePhase != .active || AppleFoundationModelsRuntime().availability != .available)
                if let diagnosticRunner {
                    Text("Nur die feste, lesende Gerätediagnose mit Qwen3 0.6B, unabhängig von der Archiv-Auswahl. Keine freien Aufträge oder Schreibaktionen.").font(.caption)
                    Button("Qwen-Diagnose lokal starten") { startDiagnostic(label: "Qwen", runner: diagnosticRunner) }
                        .accessibilityIdentifier("igentic-model-center-diagnose")
                        .disabled(job != nil || scenePhase != .active)
                    if let probe = diagnosticRunner.decisionProbe {
                        Button("Qwen-Werkzeugentscheidungen testen (synthetisch)") { startDecisionProbe(probe) }
                            .accessibilityIdentifier("igentic-model-center-decision-probe")
                            .disabled(job != nil || scenePhase != .active)
                    }
                } else {
                    Text("Diese Grundversion enthält keinen MLX-Laufzeitadapter.").font(.caption)
                }
                if let diagnosticReport { Text(diagnosticReport).textSelection(.enabled) }
            }
        }
        .navigationTitle("Lokale Modelle")
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.folder]) { result in
            guard job == nil, scenePhase == .active else { return }
            switch result {
            case .success(let url): start(source: url, pin: importPin)
            case .failure: message = "Kein Modellordner übernommen."
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { diagnosticReport = nil; capacityMessage = nil; inventory = nil }
            if phase == .background || (phase != .active && diagnosticActive) { stop() }
        }
        .onDisappear { stop() }
    }

    private func checkImportCapacity() {
        guard job == nil, scenePhase == .active else { return }
        do {
            let reading = try LocalModelImportCapacity.read(at: LocalModelArtifactStore.defaultRoot(),
                artifactBytes: selectedPin.descriptor.totalBytes)
            let status = reading.sufficient ? "Speicherreserve ausreichend" : "Speicherreserve nicht ausreichend"
            capacityMessage = "\(status). Frei: \(reading.availableBytes) Bytes. Benötigt: \(reading.requiredBytes) Bytes. Momentaufnahme; beim Import wird erneut geprüft."
        } catch {
            capacityMessage = "Freier Speicher konnte nicht zuverlässig gelesen werden. Kein bestätigter Import-Freiraum."
        }
    }

    private func start(source: URL?, pin: LocalModelMigrationCatalog.Pin) {
        guard job == nil, scenePhase == .active else { return }
        let token = UUID()
        generation = token
        inventory = nil
        message = "Prüfung läuft."
        capacityMessage = nil
        diagnosticReport = nil
        let artifactStore = store
        job = Task { @MainActor in
            defer { job = nil }
            let worker = Task.detached(priority: .utility) { () throws -> PinnedMLXSnapshot.Receipt in
                try Task.checkCancellation()
                if let source {
                    guard source.startAccessingSecurityScopedResource() else { throw LocalModelArtifactStore.Failure.invalidSource }
                    defer { source.stopAccessingSecurityScopedResource() }
                    return try artifactStore.importPinnedModel(pin, from: source)
                }
                return try artifactStore.verifyInstalledModel(pin)
            }
            do {
                let receipt = try await withTaskCancellationHandler {
                    try await worker.value
                } onCancel: { worker.cancel() }
                guard !Task.isCancelled, generation == token, scenePhase == .active else { return }
                message = "Byteprüfung erfolgreich (\(pin.rawValue)): \(receipt.fileCount) Dateien. Keine neue Inferenzfreigabe."
            } catch {
                guard !Task.isCancelled, generation == token, scenePhase == .active else { return }
                if (error as? LocalModelArtifactStore.Failure) == .alreadyPresent {
                    message = "Ziel existiert. Bitte erneut prüfen; nichts wurde ersetzt."
                } else if (error as? LocalModelArtifactStore.Failure) == .missing {
                    message = "Kein Modell im App-Speicher vorhanden."
                } else if (error as? LocalModelArtifactStore.Failure) == .insufficientSpace {
                    message = "Nicht genug freier Speicher für Modell und Sicherheitsreserve. Nichts wurde ersetzt."
                } else {
                    message = "Übernahme oder Prüfung fehlgeschlagen. Keine neue Modellfreigabe."
                }
            }
        }
    }

    private func inventoryLabel(_ status: LocalModelArtifactStore.InventoryStatus) -> String {
        switch status {
        case .missing: "Nicht vorhanden"
        case .verifiedBytes: "Bytes geprüft"
        case .rejected: "Prüfung abgelehnt"
        case .verificationUnavailable: "Prüfung nicht verfügbar"
        }
    }

    private func startInventory() {
        guard job == nil, !choosing, scenePhase == .active else { return }
        let token = UUID()
        generation = token
        inventory = nil
        diagnosticReport = nil
        capacityMessage = nil
        message = "Modellbestand wird geprüft."
        let artifactStore = store
        job = Task { @MainActor in
            defer { job = nil }
            let worker = Task.detached(priority: .utility) { try artifactStore.inventory() }
            do {
                let entries = try await withTaskCancellationHandler {
                    try await worker.value
                } onCancel: { worker.cancel() }
                guard !Task.isCancelled, generation == token, scenePhase == .active else { return }
                inventory = entries
                message = "Bestandsprüfung abgeschlossen. Keine neue Modellfreigabe."
            } catch {
                guard !Task.isCancelled, generation == token, scenePhase == .active else { return }
                message = "Bestandsprüfung nicht abgeschlossen. Kein bestätigter Gesamtbestand."
            }
        }
    }

    private func startDiagnostic(label: String, runner: LocalQwenDiagnosticRunner) {
        guard job == nil, scenePhase == .active else { return }
        let token = UUID()
        generation = token
        diagnosticActive = true
        diagnosticReport = nil
        message = "Lokale Diagnose läuft: " + label
        job = Task { @MainActor in
            defer { job = nil; diagnosticActive = false }
            do {
                let report = try await runner.run()
                guard !Task.isCancelled, generation == token, scenePhase == .active else { return }
                guard report.outcome == .completed,
                      let checkpoint = try AgentLoopDiagnosticJournal().snapshot(),
                      checkpoint.matchesTerminalReport(report), checkpoint.goal == .extended,
                      report.modelTurns == 4 else {
                    message = "Kein bestätigter Abschluss. Kein automatischer Wiederholungsversuch."
                    return
                }
                diagnosticReport = report.localReport
                message = label + ": lokale Diagnose abgeschlossen, vier bestätigte Schritte."
            } catch {
                guard !Task.isCancelled, generation == token, scenePhase == .active else { return }
                message = "Lokale Diagnose nicht bestätigt. Prüfe Modell, Ressourcen und Auftragsstatus."
            }
        }
    }

    private func startDecisionProbe(_ probe: @escaping @MainActor @Sendable () async throws -> String) {
        guard job == nil, scenePhase == .active else { return }
        let token = UUID()
        generation = token; diagnosticActive = true; diagnosticReport = nil
        message = "Synthetische Werkzeugentscheidungen werden lokal getestet."
        job = Task { @MainActor in
            defer { job = nil; diagnosticActive = false }
            do {
                let result = try await probe()
                guard !Task.isCancelled, generation == token, scenePhase == .active else { return }
                message = result
            } catch {
                guard !Task.isCancelled, generation == token, scenePhase == .active else { return }
                message = "Kein abgeschlossener Entscheidungstest. Prüfe Modell und Ressourcen."
            }
        }
    }

    private func stop() {
        inventory = nil
        diagnosticReport = nil
        guard job != nil else { return }
        generation = UUID()
        job?.cancel()
        message = "Prüfung unterbrochen. Bitte gespeicherten Zustand erneut prüfen."
    }
}
#endif
