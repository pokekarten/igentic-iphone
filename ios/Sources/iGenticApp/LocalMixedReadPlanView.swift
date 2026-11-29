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
        generation = token; plan = nil; reports = []; status = phrase.isEmpty || name.isEmpty ? "Direkter lokaler Plan ohne KI-Modell." : "Lokale KI-Werkzeugplanung läuft."
        job = Task { @MainActor in
            defer { job = nil }
            do {
                let proposed = try await LocalMixedReadPlan.prepareOnDevice(goal: objective, query: phrase, note: name)
                guard !Task.isCancelled, generation == token, scenePhase == .active else { return }
                plan = proposed; status = phrase.isEmpty || name.isEmpty ? "Plan ohne KI-Modell bereit. Bitte prüfen." : "KI-Plan bereit. Bitte prüfen."
            } catch {
                guard !Task.isCancelled, generation == token, scenePhase == .active else { return }
                status = "Kein gültiger Plan. Prüfe Eingabe und Modellverfügbarkeit."
            }
        }
    }

    private func execute(_ reviewed: LocalMixedReadPlan.Plan) {
        guard job == nil, scenePhase == .active, plan == reviewed else { return }
        let token = UUID(), workspace = LocalWorkspaceStore.defaultDirectory()
        generation = token; plan = nil; reports = []; status = "Lokale Ausführung läuft."
        job = Task { @MainActor in
            defer { job = nil }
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
