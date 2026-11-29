#if os(iOS) && canImport(SwiftUI) && canImport(FoundationModels)
import SwiftUI
import Foundation

/// Foreground-only reviewed plan; reports remain transient.
struct LocalMixedReadPlanView: View {
    @State private var goal = ""
    @State private var query = ""
    @State private var note = ""
    @State private var plan: LocalMixedReadPlan.Plan?
    @State private var reports: [String] = []
    @State private var adaptive = false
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
                Button("Werkzeuge lokal auswählen") { prepare() }
                    .accessibilityIdentifier("igentic-mixed-plan-prepare")
                    .disabled(job != nil || scenePhase != .active || goal.isEmpty || (query.isEmpty && note.isEmpty))
                Text("Mindestens Suchtext oder Notizname angeben. Die lokale KI wählt nur aus den bereitgestellten Werkzeugen und kann deren Eingaben nicht ändern.")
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
        }
        .navigationTitle("Lokale Werkzeugplanung")
        .onChange(of: goal) { _, _ in invalidate() }
        .onChange(of: query) { _, _ in invalidate() }
        .onChange(of: note) { _, _ in invalidate() }
        .onChange(of: scenePhase) { _, phase in if phase != .active { invalidate() } }
        .onDisappear { invalidate() }
    }

    private func invalidate() {
        generation = UUID(); job?.cancel(); plan = nil; reports = []
        status = "Kein bestätigter Plan."
    }

    private func prepare() {
        guard job == nil, scenePhase == .active else { return }
        let token = UUID(), objective = goal, phrase = query, name = note
        generation = token; plan = nil; reports = []; status = "Lokale Werkzeugplanung läuft."
        job = Task { @MainActor in
            defer { job = nil }
            do {
                let proposed = try await LocalMixedReadPlan.prepareOnDevice(goal: objective, query: phrase, note: name)
                guard !Task.isCancelled, generation == token, scenePhase == .active else { return }
                plan = proposed; status = "Plan bereit. Bitte prüfen."
            } catch {
                guard !Task.isCancelled, generation == token, scenePhase == .active else { return }
                status = "Kein gültiger Plan. Prüfe Eingabe und Modellverfügbarkeit."
            }
        }
    }

    private func execute(_ reviewed: LocalMixedReadPlan.Plan) {
        guard job == nil, scenePhase == .active, plan == reviewed else { return }
        let token = UUID(), workspace = LocalWorkspaceStore.defaultDirectory(), allowEarlyFinish = adaptive
        generation = token; plan = nil; reports = []; status = "Lokale Ausführung läuft."
        job = Task { @MainActor in
            defer { job = nil }
            if allowEarlyFinish && reviewed.operations.count == 2 {
                do {
                    let outcome = try await LocalMixedReadPlan.executeAdaptiveOnDevice(reviewed, workspace: workspace, confirmedByOwner: true)
                    guard !Task.isCancelled, generation == token, scenePhase == .active else { return }
                    reports = outcome.reports
                    status = outcome.skipped == nil ? "Plan abgeschlossen. Nichts gespeichert." : "KI hat zweiten Schritt ausgelassen. Zielerfüllung nicht geprüft."
                } catch {
                    guard !Task.isCancelled, generation == token, scenePhase == .active else { return }
                    status = "Plan nicht abgeschlossen. Keine Teilberichte ausgegeben."
                }
                return
            }
            let worker = Task.detached(priority: .userInitiated) {
                let start = ContinuousClock.now
                return try LocalMixedReadPlan.execute(reviewed, workspace: workspace, confirmedByOwner: true, elapsed: {
                    let d = start.duration(to: .now).components
                    return Double(d.seconds) + Double(d.attoseconds) / 1e18
                })
            }
            do {
                let output = try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
                guard !Task.isCancelled, generation == token, scenePhase == .active else { return }
                reports = output; status = "Plan abgeschlossen. Nichts gespeichert."
            } catch {
                guard !Task.isCancelled, generation == token, scenePhase == .active else { return }
                status = "Plan nicht abgeschlossen. Keine Teilberichte ausgegeben."
            }
        }
    }
}
#endif
