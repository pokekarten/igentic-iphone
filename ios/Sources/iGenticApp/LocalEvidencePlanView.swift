#if os(iOS) && canImport(SwiftUI) && canImport(FoundationModels)
import SwiftUI
import Foundation

/// Foreground-only plan preview. Report persistence requires separate owner review.
struct LocalEvidencePlanView: View {
    @State private var objective = ""
    @State private var goalOnly = true
    @State private var first = ""
    @State private var second = ""
    @State private var third = ""
    @State private var plan: LocalEvidenceModelPlan.Plan?
    @State private var reports: [LocalEvidenceTask.Result] = []
    @State private var reportName = "arbeitsbericht"
    @State private var reportPreview: LocalWorkspacePreview?
    @State private var saveFeedback = ""
    @State private var feedback = "Noch kein Plan erstellt."
    @State private var job: Task<Void, Never>?
    @State private var generation = UUID()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Form {
            Section("Auftrag") {
                TextField("Ziel", text: $objective)
                Toggle("Suchaufgaben aus dem Ziel ableiten", isOn: $goalOnly)
                if !goalOnly {
                    TextField("Suchphrase 1", text: $first)
                    TextField("Suchphrase 2", text: $second)
                    TextField("Suchphrase 3 (optional)", text: $third)
                }
                Button("Lokalen KI-Plan erstellen") { prepare() }
                    .accessibilityIdentifier("igentic-evidence-plan-prepare")
                    .disabled(job != nil || scenePhase != .active || objective.isEmpty || (!goalOnly && (first.isEmpty || second.isEmpty)))
                Text(goalOnly
                     ? "Die KI wählt bis zu drei Suchphrasen aus den Wörtern deines Ziels. Prüfe den Plan vor dem Lesen lokaler Notizen."
                     : "Die KI wählt Reihenfolge und Suchmodus für genau deine Suchphrasen. Erst nach deiner Bestätigung werden lokale Notizen gelesen.")
                    .font(.footnote)
            }
            if let plan {
                Section("Plan prüfen") {
                    ForEach(Array(plan.steps.enumerated()), id: \.offset) { index, step in
                        Text("\(index + 1). \(step.query) — \(step.mode.rawValue)")
                    }
                    Button("Diesen Plan lokal ausführen") { execute(plan) }
                        .accessibilityIdentifier("igentic-evidence-plan-execute")
                        .disabled(job != nil || scenePhase != .active)
                }
            }
            Section("Status") {
                if job != nil {
                    ProgressView()
                    Button("Abbrechen") { invalidate() }
                }
                Text(feedback).font(.footnote)
                    .accessibilityIdentifier("igentic-evidence-plan-status")
                ForEach(Array(reports.enumerated()), id: \.offset) { _, report in
                    Text(report.report).textSelection(.enabled)
                }
            }
            if !reports.isEmpty {
                Section("Arbeitsbericht als neue Notiz") {
                    TextField("Name", text: $reportName)
                        .accessibilityIdentifier("igentic-plan-report-name")
                    Button("Quellen erneut prüfen") { verifySources() }
                        .accessibilityIdentifier("igentic-plan-report-verify")
                        .disabled(job != nil || scenePhase != .active)
                    Button("Berichtsvorschau erstellen") { prepareReport() }
                        .accessibilityIdentifier("igentic-plan-report-preview")
                        .disabled(job != nil || scenePhase != .active)
                    if let reportPreview {
                        Text(reportPreview.proposed).textSelection(.enabled)
                        Button("Diesen Bericht lokal speichern") { saveReport(reportPreview) }
                            .accessibilityIdentifier("igentic-plan-report-save")
                            .disabled(job != nil || scenePhase != .active)
                    }
                    Text(saveFeedback).font(.footnote)
                        .accessibilityIdentifier("igentic-plan-report-status")
                    Text("Nur neue Notizen, maximal 8192 UTF-8-Bytes. Bei zu großem Bericht bleiben die einzelnen Suchberichte sichtbar; nichts wird abgeschnitten.")
                        .font(.footnote)
                }
            }
        }
        .navigationTitle("Lokaler KI-Arbeitsplan")
        .onChange(of: reportName) { _, _ in reportPreview = nil; saveFeedback = "" }
        .onChange(of: goalOnly) { _, _ in invalidate() }
        .onChange(of: objective) { _, _ in invalidate() }
        .onChange(of: first) { _, _ in invalidate() }
        .onChange(of: second) { _, _ in invalidate() }
        .onChange(of: third) { _, _ in invalidate() }
        .onChange(of: scenePhase) { _, phase in if phase != .active { invalidate() } }
        .onDisappear { invalidate() }
    }

    private func invalidate() {
        generation = UUID(); job?.cancel(); plan = nil; reports = []; reportPreview = nil; saveFeedback = ""
        feedback = "Kein bestätigter Arbeitsplan oder Bericht."
    }

    private func prepare() {
        guard job == nil, scenePhase == .active else { return }
        let token = UUID(), goal = objective, derive = goalOnly
        let queries = third.isEmpty ? [first, second] : [first, second, third]
        generation = token; plan = nil; reports = []; reportPreview = nil; saveFeedback = ""
        feedback = "Lokale Planung läuft."
        job = Task { @MainActor in
            defer { job = nil }
            do {
                let proposed: LocalEvidenceModelPlan.Plan
                if derive {
                    proposed = try await LocalEvidenceModelPlan.prepareGoalOnDevice(objective: goal)
                } else {
                    proposed = try await LocalEvidenceModelPlan.prepareOnDevice(objective: goal, queries: queries)
                }
                guard !Task.isCancelled, generation == token, scenePhase == .active else { return }
                plan = proposed; feedback = "Plan bereit. Bitte Reihenfolge und Suchmodi prüfen."
            } catch {
                guard !Task.isCancelled, generation == token, scenePhase == .active else { return }
                feedback = "Kein gültiger Plan. Prüfe Eingabe und lokale Modellverfügbarkeit."
            }
        }
    }

    private func verifySources() {
        guard job == nil, scenePhase == .active else { return }
        do {
            let check = try LocalEvidenceVerification.verify(reports, workspace: LocalWorkspaceStore.defaultDirectory())
            saveFeedback = "Quellenprüfung: \(check.unchanged) von \(check.checked) Zitaten unverändert; \(check.changedOrMissing) verändert oder nicht vorhanden. Momentaufnahme."
        } catch { saveFeedback = "Quellenprüfung nicht abgeschlossen." }
    }

    private func prepareReport() {
        guard job == nil, scenePhase == .active else { return }
        reportPreview = nil
        do {
            reportPreview = try LocalEvidenceReport.preview(reports, name: reportName, store: LocalWorkspaceStore())
            saveFeedback = "Nur Vorschau; nichts gespeichert."
        } catch { saveFeedback = "Keine Berichtsvorschau. Prüfe Größe, Datenschutz und freien Notiznamen." }
    }

    private func saveReport(_ reviewed: LocalWorkspacePreview) {
        guard job == nil, scenePhase == .active, reportPreview == reviewed, reportName == reviewed.name else { return }
        reportPreview = nil
        do {
            try LocalEvidenceReport.save(reviewed, store: LocalWorkspaceStore(), confirmedByOwner: true)
            saveFeedback = "Arbeitsbericht lokal gespeichert."
        } catch { saveFeedback = "Nicht gespeichert. Bitte erneut prüfen." }
    }

    private func execute(_ reviewed: LocalEvidenceModelPlan.Plan) {
        guard job == nil, scenePhase == .active, plan == reviewed else { return }
        let token = UUID(), workspace = LocalWorkspaceStore.defaultDirectory()
        generation = token; plan = nil; reports = []; reportPreview = nil; saveFeedback = ""; feedback = "Lokale Ausführung läuft."
        job = Task { @MainActor in
            defer { job = nil }
            let worker = Task.detached(priority: .userInitiated) {
                let start = ContinuousClock.now
                return try LocalEvidenceModelPlan.execute(reviewed, workspace: workspace, confirmedByOwner: true, elapsed: {
                    let d = start.duration(to: .now).components
                    return Double(d.seconds) + Double(d.attoseconds) / 1e18
                })
            }
            do {
                let output = try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
                guard !Task.isCancelled, generation == token, scenePhase == .active else { return }
                reports = output; feedback = "Alle Suchaufträge abgeschlossen. Bericht separat speichern."
            } catch {
                guard !Task.isCancelled, generation == token, scenePhase == .active else { return }
                feedback = "Arbeitsplan nicht abgeschlossen. Keine Teilberichte ausgegeben."
            }
        }
    }
}
#endif
