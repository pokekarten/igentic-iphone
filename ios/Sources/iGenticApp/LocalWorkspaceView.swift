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
                    searchHits = nil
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
                Text("Nur bereits gespeicherte iGentic-Notizen. Im Wortmodus müssen alle Suchwörter in derselben Notiz vorkommen; die Treffer werden nach Anzahl passender Zeilen sortiert. Treffer zeigen Dateinamen und Zeilenzahl; lade die gewünschte Notiz unten ausdrücklich. Keine KI, keine Cloud, kein automatisches Indexieren.")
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
                            searchHits = nil; searchStatus = nil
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
        .onChange(of: searchMode) { _, _ in searchHits = nil; searchStatus = nil }
        .onChange(of: query) { _, _ in searchHits = nil; searchStatus = nil }
        .onChange(of: name) { _, _ in preview = nil }
        .onChange(of: draft) { _, _ in preview = nil }
    }
}
#endif
