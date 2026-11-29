#if os(iOS) && canImport(SwiftUI) && canImport(FoundationModels)
import SwiftUI
import Foundation

/// Foreground-only reviewed plan; reports remain transient.
/// Retention of metadata requires a separate owner action.
struct LocalMixedReadPlanView: View {
    @State private var goal = ""
    @State private var query = ""
    @State private var note = ""
    @State private var plan: LocalMixedReadPlan.Plan?
    @State private var reports: [String] = []
    @State private var adaptive = false
    @State private var useHistory = false
    @State private var receipt: LocalMixedReadPlan.Receipt?
    @State private var history: [LocalMixedReadPlan.Receipt] = []
    @State private var historyStatus = ""
    @State private var confirmClear = false
    @State private var confirmRemove = false
    @State private var pendingRemoval: UUID?
    @State private var status = "Noch kein Plan."
    @State private var job: Task<Void, Never>?
    @State private var generation = UUID()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Form {
            Section("Auftrag und Suchbereich") {
                TextField("Ziel", text: $goal)
                TextField("Suchtext (optional)", text: $query)
                TextField("Notizname (optional)", text: $note)
                if !query.isEmpty && !note.isEmpty {
                    Toggle("Verlauf für diesen KI-Plan nutzen", isOn: $useHistory)
                        .accessibilityIdentifier("igentic-mixed-history-context")
                        .disabled(job != nil || scenePhase != .active)
                    Text("Nur zusammengefasste Werkzeugzahlen, keine Auftrags-IDs, Zeiten oder Inhalte. Kein Nachweis der Zielerfüllung.").font(.footnote)
                }
                Button(query.isEmpty || note.isEmpty ? "Lokalen Plan erstellen" : "Werkzeuge lokal auswählen") { prepare() }
                    .accessibilityIdentifier("igentic-mixed-plan-prepare")
                    .disabled(job != nil || scenePhase != .active || goal.isEmpty || (query.isEmpty && note.isEmpty))
                Text("Ein Werkzeug benötigt kein KI-Modell. Bei zwei Werkzeugen wählt die lokale KI aus den bereitgestellten Eingaben; sie kann diese nicht ändern.")
                    .font(.footnote)
            }
            if let plan {
                Section("Plan bestätigen") {
                    ForEach(Array(plan.operations.enumerated()), id: \.offset) { _, operation in
                        Text(operation == .search ? "Wissenssuche: \(plan.query)" : "Notizübersicht: \(plan.note)")
                    }
                    if plan.operations.count == 2 {
                        Toggle("KI darf zweiten Schritt auslassen", isOn: $adaptive)
                        Text("Die KI erhält nur Ziel, Werkzeugnamen und Trefferzahlen, keine Quelltexte. Ein früher Stopp beweist nicht, dass das Ziel erfüllt ist.").font(.footnote)
                    }
                    Button("Bestätigten Plan ausführen") { execute(plan) }
                        .accessibilityIdentifier("igentic-mixed-plan-execute")
                        .disabled(job != nil || scenePhase != .active)
                }
            }
            Section("Ergebnisse") {
                Text(status).accessibilityIdentifier("igentic-mixed-plan-status")
                if job != nil { Button("Abbrechen") { invalidate() } }
                ForEach(Array(reports.enumerated()), id: \.offset) { _, report in
                    Text(report).textSelection(.enabled)
                }
            }
            Section("Lokales Auftragsgedächtnis") {
                Text("Nur Werkzeugreihenfolge, ausgelassener Schritt und Abschlusszeit. Keine Ziele, Suchtexte, Notiznamen oder Ergebnisse. Maximal 32 Einträge; kein automatisches Speichern.").font(.footnote)
                if receipt != nil {
                    Button("Auftragsmetadaten speichern") { retainReceipt() }
                        .accessibilityIdentifier("igentic-mixed-history-save")
                        .disabled(job != nil || scenePhase != .active)
                }
                Button("Verlauf laden") { loadHistory() }
                    .accessibilityIdentifier("igentic-mixed-history-load")
                    .disabled(job != nil || scenePhase != .active)
                ForEach(history) { entry in
                    VStack(alignment: .leading) {
                        Text(entry.completed.map(operationLabel).joined(separator: " → "))
                        if let skipped = entry.skipped { Text("Ausgelassen: \(operationLabel(skipped))").font(.caption) }
                        Text(entry.completedAt.formatted(date: .abbreviated, time: .shortened)).font(.caption)
                        Button("Eintrag entfernen", role: .destructive) {
                            pendingRemoval = entry.id; confirmRemove = true
                        }
                        .disabled(job != nil || scenePhase != .active)
                    }
                }
                Button("Verlauf leeren", role: .destructive) { confirmClear = true }
                    .accessibilityIdentifier("igentic-mixed-history-clear")
                    .disabled(job != nil || scenePhase != .active)
                Text(historyStatus).font(.footnote)
            }
        }
        .confirmationDialog("Gespeicherte Auftragsmetadaten leeren?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Verlauf leeren", role: .destructive) { clearHistory() }
            Button("Abbrechen", role: .cancel) { }
        }
        .confirmationDialog("Diesen gespeicherten Eintrag entfernen?", isPresented: $confirmRemove, titleVisibility: .visible, presenting: pendingRemoval) { id in
            Button("Eintrag entfernen", role: .destructive) { removeHistoryEntry(id: id) }
            Button("Abbrechen", role: .cancel) { pendingRemoval = nil }
        }
        .navigationTitle("Lokale Werkzeugplanung")
        .onChange(of: useHistory) { _, _ in invalidate() }
        .onChange(of: goal) { _, _ in invalidate() }
        .onChange(of: query) { _, _ in invalidate() }
        .onChange(of: note) { _, _ in invalidate() }
        .onChange(of: scenePhase) { _, phase in if phase != .active { useHistory = false; invalidate() } }
        .onDisappear { useHistory = false; invalidate() }
    }

    private func operationLabel(_ operation: LocalMixedReadPlan.Operation) -> String {
        operation == .search ? "Wissenssuche" : "Notizübersicht"
    }

    private func retainReceipt() {
        guard job == nil, scenePhase == .active, let receipt else { return }
        do {
            try LocalMixedTaskHistory().append(receipt, confirmedByOwner: true)
            self.receipt = nil
            loadHistory()
        } catch { historyStatus = "Nicht gespeichert. Prüfe Kapazität und lokalen Speicher." }
    }

    private func loadHistory() {
        guard job == nil, scenePhase == .active else { return }
        do {
            history = Array(try LocalMixedTaskHistory().snapshot().reversed())
            historyStatus = "\(history.count) gespeicherte Auftragsmetadaten."
        } catch { history = []; historyStatus = "Verlauf nicht lesbar." }
    }

    private func removeHistoryEntry(id: UUID) {
        guard job == nil, scenePhase == .active, pendingRemoval == id,
              history.contains(where: { $0.id == id }) else { return }
        defer { pendingRemoval = nil; confirmRemove = false }
        do {
            try LocalMixedTaskHistory().remove(id: id, confirmedByOwner: true)
            invalidate()
            loadHistory()
        } catch { historyStatus = "Eintrag nicht entfernt. Lade den Verlauf erneut." }
    }

    private func clearHistory() {
        guard job == nil, scenePhase == .active else { return }
        do {
            try LocalMixedTaskHistory().clear(confirmedByOwner: true)
            invalidate(); historyStatus = "Gespeicherter Verlauf geleert."
        } catch { historyStatus = "Verlauf nicht geleert." }
    }

    private func invalidate() {
        generation = UUID(); job?.cancel(); plan = nil; reports = []; receipt = nil
        history = []; historyStatus = ""; confirmClear = false; confirmRemove = false; pendingRemoval = nil
        status = "Kein bestätigter Plan."
    }

    private func prepare() {
        guard job == nil, scenePhase == .active else { return }
        let token = UUID(), objective = goal, phrase = query, name = note, includeHistory = useHistory
        generation = token; plan = nil; reports = []; receipt = nil; status = phrase.isEmpty || name.isEmpty ? "Direkter lokaler Plan ohne KI-Modell." : "Lokale KI-Werkzeugplanung läuft."
        job = Task { @MainActor in
            defer { job = nil }
            do {
                let proposed = try await LocalMixedReadPlan.prepareOnDevice(goal: objective, query: phrase, note: name, useHistory: includeHistory)
                guard !Task.isCancelled, generation == token, scenePhase == .active else { return }
                plan = proposed; status = phrase.isEmpty || name.isEmpty ? "Plan ohne KI-Modell bereit. Bitte prüfen." : "KI-Plan bereit. Bitte prüfen."
            } catch {
                guard !Task.isCancelled, generation == token, scenePhase == .active else { return }
                status = "Kein gültiger Plan. Prüfe Eingabe, Modellverfügbarkeit und ggf. gespeicherten Verlauf."
            }
        }
    }

    private func execute(_ reviewed: LocalMixedReadPlan.Plan) {
        guard job == nil, scenePhase == .active, plan == reviewed else { return }
        let token = UUID(), workspace = LocalWorkspaceStore.defaultDirectory(), allowEarlyFinish = adaptive
        generation = token; plan = nil; reports = []; receipt = nil; status = "Lokale Ausführung läuft."
        job = Task { @MainActor in
            defer { job = nil }
            if allowEarlyFinish && reviewed.operations.count == 2 {
                do {
                    let outcome = try await LocalMixedReadPlan.executeAdaptiveOnDevice(reviewed, workspace: workspace, confirmedByOwner: true)
                    guard !Task.isCancelled, generation == token, scenePhase == .active else { return }
                    reports = outcome.reports; receipt = outcome.receipt
                    status = outcome.skipped == nil ? "Plan abgeschlossen. Nichts gespeichert." : "KI hat zweiten Schritt ausgelassen. Zielerfüllung nicht geprüft."
                } catch {
                    guard !Task.isCancelled, generation == token, scenePhase == .active else { return }
                    status = "Plan nicht abgeschlossen. Keine Teilberichte ausgegeben."
                }
                return
            }
            let worker = Task.detached(priority: .userInitiated) {
                let start = ContinuousClock.now
                return try LocalMixedReadPlan.executeRecorded(reviewed, workspace: workspace, confirmedByOwner: true, elapsed: {
                    let d = start.duration(to: .now).components
                    return Double(d.seconds) + Double(d.attoseconds) / 1e18
                })
            }
            do {
                let output = try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
                guard !Task.isCancelled, generation == token, scenePhase == .active else { return }
                reports = output.reports; receipt = output.receipt; status = "Plan abgeschlossen. Nichts gespeichert."
            } catch {
                guard !Task.isCancelled, generation == token, scenePhase == .active else { return }
                status = "Plan nicht abgeschlossen. Keine Teilberichte ausgegeben."
            }
        }
    }
}
#endif
