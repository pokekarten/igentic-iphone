#if os(iOS) && canImport(SwiftUI) && canImport(PhotosUI) && canImport(Vision) && canImport(FoundationModels)
import SwiftUI
import PhotosUI
import AgentCore

public struct AgentLoopDocumentView: View {
    @State private var selection: PhotosPickerItem?
    @State private var focus = "Wichtige Fakten, Termine und Aufgaben"
    @State private var additionalFocus = ""
    @State private var job: Task<Void, Never>?
    @State private var result: AgentLoopDocumentResult?
    @State private var generation = UUID()
    @Environment(\.scenePhase) private var scenePhase

    public init() {}
    public var body: some View {
        Form {
            Section("Ohne Sprachmodell") {
                NavigationLink("Nativer Auftrag mit Stichwortsuche") { AgentLoopKeywordTaskView() }
                    .accessibilityIdentifier("igentic-native-keyword-task")
            }
            Section("Lokaler Dokumenten-Agent") {
                Text("Wähle ein Bild und starte den Agenten. Er erkennt Text, lässt die lokale KI wichtige Zeilen auswählen und übernimmt ausschließlich unveränderte OCR-Quellzeilen. Prüfe diese am Original. Keine Speicherung oder Cloud-Übertragung durch iGentic; iOS kann das gewählte Bild aus deiner Fotomediathek nachladen.")
                PhotosPicker(selection: $selection, matching: .images) {
                    Label("Bild auswählen", systemImage: "doc.viewfinder")
                }.disabled(job != nil)
                TextField("Was soll der Agent finden?", text: $focus)
                    .disabled(job != nil)
                TextField("Zweite konkrete Frage (optional)", text: $additionalFocus)
                    .disabled(job != nil)
                Text("Bei zwei Fragen sucht die lokale KI getrennt nach jeweils einer Quellzeile. Fehlende Antworten stoppen die Auswahl.")
                    .font(.caption)
                Button("Dokument lokal auswerten") { start() }
                    .disabled(selection == nil || job != nil || scenePhase != .active || focus.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("igentic-document-agent-start")
                if job != nil {
                    ProgressView("OCR und lokale KI laufen")
                    Button("Abbrechen") { stop() }
                }
            }
            if let result {
                Section("Ergebnis") {
                    Text(result.outcome == .completed ? "Quellzeilen aus \(result.sourceLineCount) erkannten Zeilen" : "Gestoppt: \(result.outcome.rawValue)")
                    ForEach(Array(result.excerpts.enumerated()), id: \.offset) { _, excerpt in
                        Text(excerpt).textSelection(.enabled)
                    }
                    Text("Die Auswahl ist keine vollständige Zusammenfassung; OCR und Relevanz können fehlerhaft sein.").font(.caption)
                }
            }
        }
        .navigationTitle("Dokumenten-Agent")
        .onChange(of: additionalFocus) { _, _ in stop(); result = nil }
        .onChange(of: focus) { _, _ in stop(); result = nil }
        .onChange(of: selection) { _, _ in stop(); result = nil }
        .onChange(of: scenePhase) { _, phase in if phase != .active { stop(); result = nil } }
        .onDisappear { stop(); result = nil }
    }
    private func stop() {
        generation = UUID()
        job?.cancel()
        // Do not start another OCR/model operation until this one returns.
        result = nil
    }
    private func start() {
        guard job == nil, scenePhase == .active, let item = selection else { return }
        result = nil
        let query = focus
        let second = additionalFocus.trimmingCharacters(in: .whitespacesAndNewlines)
        let token = UUID()
        generation = token
        job = Task { @MainActor in
            defer { job = nil }
            let outcome: AgentLoopDocumentResult
            if let data = try? await item.loadTransferable(type: Data.self) {
                if Task.isCancelled || generation != token { return }
                outcome = await AgentLoopDocumentWorkflow.runOnDevice(image: data, focus: query, additionalFocus: second.isEmpty ? nil : second)
            } else {
                outcome = .init(outcome: .inputRejected, sourceLineCount: 0, excerpts: [])
            }
            guard !Task.isCancelled, generation == token, scenePhase == .active else { return }
            result = outcome
        }
    }
}
/// Explicit owner-driven local task. No Siri, ChatGPT, language model or
/// network fallback. Photo availability is controlled by iOS Photos.
private struct AgentLoopKeywordTaskView: View {
    @State private var selection: PhotosPickerItem?
    @State private var first = ""
    @State private var second = ""
    @State private var job: Task<Void, Never>?
    @State private var generation = UUID()
    @State private var result: AgentLoopLocalTaskController.Result?
    @State private var record: AgentLoopLocalTaskJournal.Record?
    @State private var journalBlocked = true
    @State private var message: String?
    @Environment(\.scenePhase) private var scenePhase
    private let journal = AgentLoopLocalTaskJournal()
    private let workspace = LocalWorkspaceStore()
    @State private var noteName = "dokument"
    @State private var noteDraft: LocalWorkspaceSourceDraft?
    @State private var noteFeedback: String?

    private var keywords: [String] {
        [first, second].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    var body: some View {
        Form {
            Section("Nativer Auftrag") {
                Text("Diagnose und lokale OCR mit exakter Stichwortsuche. Kein Sprachmodell nötig. Verwende ein bereits lokal verfügbares Bild. Jede Suchphrase muss genau eine Zeile treffen; das Ergebnis ist keine semantische Antwort.")
                PhotosPicker(selection: $selection, matching: .images) {
                    Label("Bild auswählen", systemImage: "doc.viewfinder")
                }.disabled(job != nil)
                TextField("Stichwort, z. B. Ort", text: $first).disabled(job != nil)
                TextField("Zweites Stichwort (optional)", text: $second).disabled(job != nil)
                Button("Auftrag lokal starten") { start() }
                    .accessibilityIdentifier("igentic-native-keyword-start")
                    .disabled(job != nil || selection == nil || scenePhase != .active || journalBlocked
                        || record?.status == .running || !AgentLoopDocumentWorkflow.validKeywords(keywords))
                if job != nil {
                    ProgressView("Lokaler Auftrag läuft")
                    Button("Abbrechen") { stop() }
                }
            }
            Section("Auftragsstatus") {
                if journalBlocked { Text("Auftragsspeicher derzeit nicht verfügbar.") }
                if let record {
                    Text(record.status == .running ? "Unterbrochener Auftrag" : record.status == .completed ? "Letzter Auftrag abgeschlossen" : "Letzter Auftrag gestoppt")
                    Text("Gespeicherte Schritte: \(record.stages.count)/2")
                    if record.status == .running {
                        Text("Keine automatische Wiederholung. Verwirf den alten Auftrag, bevor du mit neu ausgewähltem Bild startest.")
                        Button("Unterbrochenen Auftrag verwerfen") { abandon(record.id) }
                            .disabled(job != nil || journalBlocked || scenePhase != .active)
                    }
                }
                if let message { Text(message) }
                Button("Status aktualisieren") { refresh() }.disabled(job != nil)
            }
            if let result, result.outcome == .completed, let id = result.attemptID,
               record?.id == id, record?.status == .completed {
                Section("Ergebnis dieses Auftrags") {
                    if let report = result.localDiagnostics { Text(report) }
                    ForEach(Array(result.localExcerpts.enumerated()), id: \.offset) { _, excerpt in
                        Text(excerpt).textSelection(.enabled)
                    }
                    Text("Vergleiche die erkannten Zeilen mit dem Original. Ohne deine ausdrückliche Freigabe wird nur der Auftragsstatus gespeichert.").font(.caption)
                    TextField("Name der lokalen Notiz", text: $noteName)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("igentic-native-note-name")
                    Button("Quellzeilen als Notiz prüfen") { prepareNote(result) }
                        .accessibilityIdentifier("igentic-native-note-preview")
                        .disabled(job != nil || scenePhase != .active || journalBlocked)
                    if let noteDraft, noteDraft.attemptID == id {
                        Text("Vorher: " + (noteDraft.preview.previous ?? "(neue Notiz)"))
                            .textSelection(.enabled)
                        Text("Nachher: " + noteDraft.preview.proposed).textSelection(.enabled)
                        Button("Diese Quellzeilen lokal speichern") { saveNote(noteDraft) }
                            .accessibilityIdentifier("igentic-native-note-save")
                            .disabled(job != nil || scenePhase != .active || journalBlocked)
                    }
                    if let noteFeedback { Text(noteFeedback).font(.footnote) }
                }
                .accessibilityIdentifier("igentic-native-keyword-result")
            }
        }
        .navigationTitle("Offline-Auftrag")
        .onAppear { refresh() }
        .onChange(of: selection) { _, _ in stop() }
        .onChange(of: first) { _, _ in stop() }
        .onChange(of: second) { _, _ in stop() }
        .onChange(of: noteName) { _, _ in clearNote() }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { stop() } else if job == nil { refresh() }
        }
        .onDisappear { stop() }
    }

    private func refresh() {
        guard scenePhase == .active else { record = nil; journalBlocked = true; clearNote(); return }
        do {
            record = try journal.snapshot(); journalBlocked = false
            if let result, record?.id != result.attemptID || record?.status != .completed {
                self.result = nil; clearNote()
            }
        } catch { record = nil; journalBlocked = true; result = nil; clearNote() }
    }

    private func abandon(_ id: UUID) {
        guard job == nil, scenePhase == .active else { return }
        result = nil; selection = nil
        do { try journal.abandon(id: id); message = "Alter Auftrag verworfen." }
        catch { message = "Auftrag konnte nicht verworfen werden." }
        refresh()
    }

    private func clearNote() {
        noteDraft = nil; noteFeedback = nil
    }

    private func prepareNote(_ result: AgentLoopLocalTaskController.Result) {
        guard job == nil, scenePhase == .active, !journalBlocked else { return }
        clearNote()
        do {
            noteDraft = try LocalWorkspaceSourceDraft.prepare(result: result, name: noteName,
                journal: journal, store: workspace)
            noteFeedback = "Nur Vorschau. Noch nichts gespeichert."
        } catch { noteFeedback = "Vorschau nicht möglich. Prüfe Notizname und Auftragsstatus." }
    }

    private func saveNote(_ draft: LocalWorkspaceSourceDraft) {
        guard job == nil, scenePhase == .active, !journalBlocked,
              result?.attemptID == draft.attemptID, draft.preview.name == noteName,
              let current = noteDraft, current.attemptID == draft.attemptID,
              current.preview == draft.preview else { return }
        noteDraft = nil
        do {
            try current.save(journal: journal, store: workspace, confirmedByOwner: true)
            noteFeedback = "Quellzeilen lokal gespeichert. Du findest sie im lokalen Arbeitsbereich."
        } catch { noteFeedback = "Nicht gespeichert. Erstelle eine neue Vorschau." }
    }

    private func stop() {
        generation = UUID(); job?.cancel(); result = nil; message = nil; clearNote()
    }

    private func start() {
        guard job == nil, scenePhase == .active, !journalBlocked, record?.status != .running,
              let item = selection, AgentLoopDocumentWorkflow.validKeywords(keywords) else { return }
        let requested = keywords
        let token = UUID()
        generation = token; result = nil; record = nil; message = nil; clearNote()
        job = Task { @MainActor in
            defer { job = nil; refresh() }
            let start = ContinuousClock.now
            do {
                let outcome = try await AgentLoopLocalTaskController.runKeywordTask(journal: journal,
                    keywords: requested, readStatus: { AgentLoopDeviceStatusReader.read() },
                    checkModel: { AppleFoundationModelsRuntime().availability == .available },
                    recognize: {
                        try Task.checkCancellation()
                        guard let data = try await item.loadTransferable(type: Data.self) else {
                            throw CocoaError(.fileReadUnknown)
                        }
                        try Task.checkCancellation()
                        return try await AgentLoopDocumentWorkflow.recognizeOnDevice(image: data)
                    }, elapsed: {
                        let d = start.duration(to: .now).components
                        return Double(d.seconds) + Double(d.attoseconds) / 1e18
                    })
                guard !Task.isCancelled, generation == token, scenePhase == .active else { return }
                result = outcome
                if outcome.outcome != .completed {
                    message = "Auftrag gestoppt: \(String(describing: outcome.outcome)). Prüfe Bild und Suchphrasen."
                }
            } catch {
                if !Task.isCancelled, generation == token, scenePhase == .active {
                    message = "Auftrag nicht bestätigt. Prüfe den gespeicherten Zustand."
                }
            }
        }
    }
}
#endif
