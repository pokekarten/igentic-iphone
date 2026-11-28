#if os(iOS) && canImport(SwiftUI)
import SwiftUI

/// Owner-started, local development instrumentation. No remote test trigger.
@MainActor
struct OfflineTestLabView: View {
    @State private var reports: [OfflineTestLab.Report] = []
    @State private var job: Task<Void, Never>?
    @State private var selected: UUID?
    @State private var message = "Noch kein Testlauf."
    @Environment(\.scenePhase) private var scenePhase
    private let history = OfflineTestHistory()

    var body: some View {
        Form {
            Section("Offline-Selbsttest") {
                Text("Feste synthetische Tests und lesende Gerätediagnose. Keine Modellinferenz, keine Berechtigungsabfragen, keine Internetanfrage. Netzwerkzustand wird nicht gemessen.")
                    .font(.footnote)
                Button("Selbsttest starten") { start() }
                    .disabled(job != nil || scenePhase != .active)
                    .accessibilityIdentifier("igentic-test-lab-start")
                if job != nil {
                    ProgressView("Tests laufen")
                    Button("Abbrechen") { job?.cancel() }
                }
                Text(message).accessibilityIdentifier("igentic-test-lab-status")
            }
            Section("Letzte 10 Testläufe") {
                if reports.isEmpty { Text("Keine gespeicherten Testberichte.") }
                ForEach(reports, id: \.run) { report in
                    Button {
                        selected = report.run
                    } label: {
                        VStack(alignment: .leading) {
                            Text(report.date, style: .date)
                            Text(report.date, style: .time)
                            Text("\(report.measurements.filter { $0.outcome == .passed }.count)/\(report.measurements.count) bestanden · \(report.environment.rawValue)")
                                .font(.caption)
                        }
                    }
                }
            }
            if let report = reports.first(where: { $0.run == selected }) {
                Section("Testergebnisse") {
                    Text("OS \(report.osVersion) · App-Build \(report.appBuild)")
                    ForEach(report.measurements, id: \.test) { row in
                        VStack(alignment: .leading) {
                            Text(row.test.rawValue)
                            Text("\(row.outcome.rawValue) · \(row.microseconds) µs").font(.caption)
                        }
                    }
                    if let data = try? OfflineTestHistory.encode([report]) {
                        ShareLink(item: String(decoding: data, as: UTF8.self)) {
                            Label("JSON-Bericht teilen", systemImage: "square.and.arrow.up")
                        }
                        .accessibilityIdentifier("igentic-test-lab-export")
                    }
                    Text("Teilen ist optional. Der Bericht enthält Zeit, OS, App-Build, zufällige Lauf-ID, Teststatus und Laufzeiten, keine persönlichen Inhalte. Ein App-Build ist kein Git-Commit-Nachweis.")
                        .font(.footnote)
                }
            }
        }
        .navigationTitle("Offline-Testlabor")
        .onAppear { refresh() }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { job?.cancel() }
            else if job == nil { refresh() }
        }
        .onDisappear { job?.cancel() }
    }

    private func refresh() {
        do {
            reports = try history.load()
            if !reports.contains(where: { $0.run == selected }) { selected = reports.first?.run }
        } catch {
            reports = []; selected = nil
            message = "Testhistorie nicht lesbar; sie wird nicht überschrieben."
        }
    }

    private func start() {
        guard job == nil, scenePhase == .active else { return }
        message = "Lokaler Testlauf gestartet."
        job = Task { @MainActor in
            defer { job = nil }
            do {
                let result = try await OfflineTestLab.run()
                try Task.checkCancellation()
                guard scenePhase == .active else { return }
                reports = try history.append(result)
                selected = result.run
                message = "Testlauf lokal gespeichert."
            } catch is CancellationError {
                message = "Abgebrochen; kein neuer Testbericht gespeichert."
            } catch {
                message = "Testlauf oder Speicherung fehlgeschlagen. Kein neuer bestätigter Bericht."
            }
        }
    }
}
#endif
