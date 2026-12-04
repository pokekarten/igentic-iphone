#if os(iOS) && canImport(SwiftUI)
import SwiftUI

/// The sole iPhone-side review UI for a result returned through Shortcuts.
/// Model text is displayed as untrusted data and never dispatched as a command.
public struct AgentLoopInboxView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var exchange: AgentLoopExchange?
    @State private var errorMessage: String?
    @State private var confirmingClear = false
    @State private var reviewedClear: AgentLoopExchange?
    @State private var followUpTask = ""
    @State private var followUpID: UUID?
    @State private var confirmedDraft = ""
    @State private var confirmingFollowUp = false
    private let store = AgentLoopShortcutExchangeStore()

    public init() {}

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Label("KI-Loop – lokale Rückgabe", systemImage: "arrow.triangle.2.circlepath")
                    .font(.headline)
                Text("Die Modellantwort bleibt in iGentic, bis du sie prüfst oder löschst. Es wird kein iPhone-Befehl automatisch ausgeführt.")
                    .font(.subheadline).foregroundStyle(.secondary)

                if let exchange {
                    Text("Dein Auftrag").font(.headline)
                    Text(exchange.task)
                        .textSelection(.enabled)
                        .accessibilityIdentifier("igentic-loop-task")
                    if let answer = exchange.answer {
                        Text("KI-Antwort – noch nicht freigegeben").font(.headline)
                        Text(answer)
                            .textSelection(.enabled)
                            .accessibilityIdentifier("igentic-loop-received-answer")
                        Label("Nur Textvorschlag, kein Befehl und keine Freigabe",
                              systemImage: "lock.shield")
                            .font(.caption).foregroundStyle(.secondary)
                        TextField("Nächste Frage oder Aufgabe", text: $followUpTask, axis: .vertical)
                            .accessibilityIdentifier("igentic-loop-followup-input")
                        Text("Die bisherige Antwort wird nach deiner Bestätigung lokal ersetzt. Nur dein neuer Text wird vorbereitet; es wird nichts automatisch gesendet.")
                            .font(.footnote).foregroundStyle(.secondary)
                        Button("Folgeauftrag lokal vorbereiten") {
                            followUpID = exchange.id
                            confirmedDraft = followUpTask
                            confirmingFollowUp = true
                        }
                        .disabled(followUpTask.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier("igentic-loop-followup-prepare")
                        .confirmationDialog("Bisherigen Auftrag und Antwort ersetzen?", isPresented: $confirmingFollowUp) {
                            Button("Ersetzen und lokal vorbereiten", role: .destructive) {
                                prepareFollowUp()
                            }
                            Button("Abbrechen", role: .cancel) {
                                followUpID = nil
                                confirmedDraft = ""
                            }
                        }
                    } else {
                        Label("Warte auf die Rückgabe durch Kurzbefehle",
                              systemImage: "clock")
                            .accessibilityIdentifier("igentic-loop-awaiting-answer")
                        Text("Starte den auf deinem iPhone eingerichteten Kurzbefehl „iGentic KI Loop“. Er nutzt bei Bedarf die ChatGPT-Erweiterung und übergibt das Ergebnis wieder an iGentic.")
                            .font(.footnote)
                        Link(destination: AgentLoopShortcutSetup.runURL) {
                            Label("iGentic KI Loop in Kurzbefehle starten", systemImage: "play.circle")
                        }
                        .accessibilityIdentifier("igentic-loop-inbox-launch-shortcut")
                    }
                    Button("Auftrag und Antwort löschen", role: .destructive) {
                        reviewedClear = exchange
                        confirmingClear = true
                    }
                    .accessibilityIdentifier("igentic-loop-clear")
                } else {
                    Label("Kein offener KI-Auftrag", systemImage: "tray")
                        .accessibilityIdentifier("igentic-loop-empty")
                }

                if let errorMessage {
                    Text(errorMessage).font(.footnote).foregroundStyle(.red)
                }
                Button("Status aktualisieren") { refresh() }
                    .accessibilityIdentifier("igentic-loop-refresh")
            }
            .padding()
        }
        .navigationTitle("KI-Antwort prüfen")
        .onAppear { refresh() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { refresh() }
        }
        .confirmationDialog(
            "Auftrag und Antwort endgültig lokal löschen?",
            isPresented: $confirmingClear
        ) {
            Button("Löschen", role: .destructive) {
                guard let reviewed = reviewedClear else { return }
                defer { reviewedClear = nil }
                do { try store.clear(reviewed: reviewed); refresh() }
                catch { refresh(); errorMessage = error.localizedDescription }
            }
            Button("Abbrechen", role: .cancel) { reviewedClear = nil }
        }
    }

    private func prepareFollowUp() {
        guard let id = followUpID else { return }
        defer { followUpID = nil; confirmedDraft = "" }
        do {
            try store.prepareFollowUp(task: confirmedDraft, after: id)
            followUpTask = ""
            refresh()
        } catch {
            refresh()
            errorMessage = error.localizedDescription
        }
    }

    private func refresh() {
        do {
            let latest = try store.snapshot()
            if exchange?.id != latest?.id { followUpTask = "" }
            exchange = latest
            errorMessage = nil
        } catch {
            exchange = nil
            followUpTask = ""
            errorMessage = "Lokale KI-Antwort nicht lesbar. Es wurde nichts ausgeführt."
        }
    }
}
#endif
