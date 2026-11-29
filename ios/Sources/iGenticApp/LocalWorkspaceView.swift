#if os(iOS) && canImport(SwiftUI)
import SwiftUI

/// The owner, not a model or remote tool, chooses when a local note is saved.
public struct LocalWorkspaceView: View {
    private let store = LocalWorkspaceStore()
    @State private var name = "notiz"
    @State private var draft = ""
    @State private var preview: LocalWorkspacePreview?
    @State private var feedback = "Keine Änderung ausgeführt."
    @State private var query = ""
    @State private var searchMode: LocalWorkspaceSearch.Mode = .literal
    @State private var searchHits: [LocalWorkspaceSearch.Hit]?
    @State private var searchStatus: String?
    @State private var report: LocalWorkspaceSearch.Report?
    @State private var focus = ""
    @State private var refined: LocalWorkspaceSearch.Report?
    @State private var refinementStatus: String?
    @State private var job: Task<Void, Never>?
    @State private var generation = UUID()
    @Environment(\.scenePhase) private var scenePhase

    public init() {}

    public var body: some View {
        Form {
            Section("Lokales Wissen durchsuchen") {
                TextField("Suchphrase", text: $query)
                    .accessibilityIdentifier("igentic-workspace-search-query")
                Picker("Suchmodus", selection: $searchMode) {
                    Text("Genaue Phrase").tag(LocalWorkspaceSearch.Mode.literal)
                    Text("Alle Wörter").tag(LocalWorkspaceSearch.Mode.allTerms)
                }
                .accessibilityIdentifier("igentic-workspace-search-mode")
                Button("Eigene Notizen durchsuchen") {
                    stopRefinement(); searchHits = nil; report = nil
                    do {
                        searchHits = try LocalWorkspaceSearch.search(query: query, mode: searchMode, store: store)
                        searchStatus = "Lokale Suche abgeschlossen."
                    } catch {
                        searchStatus = "Suche nicht abgeschlossen. Prüfe Suchtext (1–128 UTF-8-Bytes, höchstens acht verschiedene Wörter im Wortmodus) und Notizen (höchstens 64, insgesamt 128 Verzeichniseinträge)."
                    }
                }
                .accessibilityIdentifier("igentic-workspace-search-start")
                if let searchStatus { Text(searchStatus).font(.footnote) }
                if let searchHits {
                    if searchHits.isEmpty { Text("Keine Treffer.") }
                    ForEach(searchHits, id: \.name) { hit in
                        VStack(alignment: .leading) {
                            Text(hit.name)
                            Text("\(hit.matchingLines) passende Zeilen").font(.caption)
                        }
                    }
                }
                Button("Lokalen Belegauszug erstellen") {
                    stopRefinement(); searchHits = nil; report = nil
                    do {
                        report = try LocalWorkspaceSearch.report(query: query, mode: searchMode, store: store)
                        searchStatus = "Belegauszug lokal erstellt; nichts gespeichert."
                    } catch {
                        searchStatus = "Belegauszug nicht erstellt. Prüfe Suchtext und Notizen."
                    }
                }
                .accessibilityIdentifier("igentic-workspace-report-start")
                if let report {
                    Text(report.text).textSelection(.enabled)
                        .accessibilityIdentifier("igentic-workspace-report-result")
                    Button("Belegauszug in Notiz-Editor übernehmen (Entwurf ersetzen)") {
                        preview = nil
                        name = "suchbericht"
                        draft = report.text
                        feedback = "Belegauszug als Entwurf übernommen. Prüfe die Änderung vor dem Speichern."
                    }
                    .disabled(report.includedLines == 0)
                    .accessibilityIdentifier("igentic-workspace-report-draft")

                }
                #if canImport(Vision) && canImport(FoundationModels)
                NavigationLink("Mehrere Suchaufträge mit lokaler KI planen") { LocalEvidencePlanView() }
                    .accessibilityIdentifier("igentic-workspace-agent-plan")
                NavigationLink("Lokale Werkzeuge mit KI kombinieren") { LocalMixedReadPlanView() }
                    .accessibilityIdentifier("igentic-workspace-mixed-plan")
                TextField("Frage an die gefundenen Quellen", text: $focus)
                    .accessibilityIdentifier("igentic-workspace-agent-focus")
                Button("Agentenauftrag starten (adaptive Suche + lokale KI)") { startRefinement(nil) }
                    .accessibilityIdentifier("igentic-workspace-agent-task")
                    .disabled(job != nil || scenePhase != .active || query.isEmpty
                              || !AgentLoopDocumentWorkflow.allowedFocus(focus))
                if let report {
                    Button("Lokale KI: relevante Quellzeilen auswählen") { startRefinement(report) }
                        .accessibilityIdentifier("igentic-workspace-agent-start")
                        .disabled(job != nil || scenePhase != .active || report.includedLines == 0
                                  || !AgentLoopDocumentWorkflow.allowedFocus(focus))
                }
                if job != nil {
                    ProgressView("Lokale Auswahl läuft")
                    Button("Auswahl abbrechen") { stopRefinement() }
                }
                if let refinementStatus { Text(refinementStatus).font(.footnote) }
                if let refined {
                    Text(refined.text).textSelection(.enabled)
                        .accessibilityIdentifier("igentic-workspace-agent-result")
                    Button("KI-Auswahl in Notiz-Editor übernehmen (Entwurf ersetzen)") {
                        preview = nil; name = "quellenauswahl"; draft = refined.text
                        feedback = "Auswahl als Entwurf übernommen. Prüfe Quellen und Inhalt vor dem Speichern."
                    }
                }
                #endif
                Text("Nur bereits gespeicherte iGentic-Notizen. Im Wortmodus müssen alle Suchwörter in derselben Notiz vorkommen; die Treffer werden nach Anzahl passender Zeilen sortiert. Die normale Suche zeigt nur Dateinamen und Zeilenzahl. Der ausdrücklich gestartete Belegauszug zeigt bis zu acht vollständige passende Zeilen (je höchstens 512 Bytes) mit Quellenangabe in Namens- und Zeilenreihenfolge. Die optionale KI-Auswahl verarbeitet nur diese Treffer lokal mit Apple Foundation Models. Keine Cloud, kein automatisches Indexieren.")
                    .font(.footnote)
            }
            Section("Eigene Notiz") {
                TextField("Name (ohne Dateiendung)", text: $name)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("igentic-workspace-name")
                Button("Notiz laden") {
                    do {
                        draft = try store.read(name: name) ?? ""
                        feedback = "Notiz lokal geladen oder neu angelegt."
                    } catch { feedback = "Nicht lesbar: \(error.localizedDescription)" }
                }
                Button("Gespeicherten Arbeitsbericht prüfen") {
                    do {
                        let check = try LocalEvidenceVerification.verifySaved(name: name, workspace: LocalWorkspaceStore.defaultDirectory())
                        feedback = "Gespeicherte Quellen: \(check.unchanged) von \(check.checked) Zitaten unverändert; \(check.changedOrMissing) verändert oder nicht vorhanden. Keine Echtheitsprüfung."
                    } catch { feedback = "Keine bestätigte Quellenprüfung des gespeicherten Berichts." }
                }
                .accessibilityIdentifier("igentic-workspace-verify-saved-report")
                .disabled(job != nil || scenePhase != .active || name.isEmpty)
                TextEditor(text: $draft)
                    .frame(minHeight: 130)
                    .accessibilityIdentifier("igentic-workspace-editor")
                Button("Änderung prüfen") {
                    do {
                        preview = try store.preview(name: name, text: draft)
                        feedback = "Nur Vorschau. Noch nichts gespeichert."
                    } catch {
                        preview = nil
                        feedback = "Prüfung fehlgeschlagen: \(error.localizedDescription)"
                    }
                }
                .accessibilityIdentifier("igentic-workspace-preview")
                Text(feedback).font(.footnote).accessibilityIdentifier("igentic-workspace-status")
            }
            if let preview {
                Section("Vorher – \(preview.name)") {
                    Text(preview.previous ?? "(noch keine Notiz)")
                        .textSelection(.enabled)
                }
                Section("Nachher – nur lokale Vorschau") {
                    Text(preview.proposed.isEmpty ? "(leer)" : preview.proposed)
                        .textSelection(.enabled)
                    Button("Diese Version lokal speichern") {
                        do {
                            try store.apply(preview, confirmedByOwner: true)
                            feedback = "Nach ausdrücklichem Tippen lokal gespeichert."
                            stopRefinement(); searchHits = nil; searchStatus = nil; report = nil
                        } catch {
                            feedback = "Nicht gespeichert: \(error.localizedDescription)"
                        }
                        self.preview = nil
                    }
                    .accessibilityIdentifier("igentic-workspace-save")
                }
            }
            Section("Sicherheit") {
                Text("Nur .txt-Dateien mit sicheren Namen, maximal 8 KiB. Speicherung ausschließlich im iGentic-App-Sandbox. Kein Shell-Zugriff, keine automatische Synchronisierung und kein direktes Modell- oder Plugin-Schreibrecht.")
                    .font(.footnote)
            }
        }
        .navigationTitle("Lokaler Arbeitsbereich")
        .onChange(of: searchMode) { _, _ in stopRefinement(); searchHits = nil; searchStatus = nil; report = nil }
        .onChange(of: query) { _, _ in stopRefinement(); searchHits = nil; searchStatus = nil; report = nil }
        .onChange(of: focus) { _, _ in stopRefinement() }
        .onChange(of: scenePhase) { _, phase in if phase != .active { stopRefinement(); report = nil; searchHits = nil; searchStatus = nil } }
        .onDisappear { stopRefinement() }
        .onChange(of: name) { _, _ in preview = nil }
        .onChange(of: draft) { _, _ in preview = nil }
    }

    private func stopRefinement() {
        generation = UUID(); job?.cancel(); refined = nil; refinementStatus = nil
    }

    #if canImport(Vision) && canImport(FoundationModels)
    private func startRefinement(_ report: LocalWorkspaceSearch.Report?) {
        guard job == nil, scenePhase == .active else { return }
        let token = UUID(), question = focus, search = query
        generation = token; refined = nil; refinementStatus = nil
        if report == nil { self.report = nil; searchHits = nil; searchStatus = nil }
        job = Task { @MainActor in
            defer { job = nil }
            let result: LocalWorkspaceAgent.Result
            if let report {
                result = await LocalWorkspaceAgent.refineOnDevice(report: report, focus: question)
            } else {
                result = await LocalWorkspaceAgent.runTaskOnDevice(query: search, focus: question,
                    workspace: LocalWorkspaceStore.defaultDirectory())
            }
            guard !Task.isCancelled, generation == token, scenePhase == .active else { return }
            refined = result.report
            refinementStatus = result.outcome == .completed
                ? "Lokale KI-Auswahl abgeschlossen. Bitte fachlich prüfen."
                : "Keine bestätigte KI-Auswahl (\(result.outcome.rawValue))."
        }
    }
    #endif
}
#endif
