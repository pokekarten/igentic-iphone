# Physische Teilabnahme am 28. November 2026

**Basis:** iPhone Air, iOS 27.2.1, CoreDevice über WLAN. Signierter Debug-Build aus `4a7fb636a68c6f8c557a3a2fb68eb79307dfc29c` (#433), einschließlich `46809a7706d7145b5dd662707e0518e71744f528` (#436). Separater Checkout. Installiertes Model Lab 0.1 (1) separat verwendet. Dessen installierte Binärdatei wurde keinem aktuellen Quellcommit zugeordnet.

| Funktion und erwartetes Ergebnis | Methode / tatsächliches Ergebnis | Status |
|---|---|---|
| WLAN, Update und erneuter Start | Anfänglich kein aktiver Tunnel. CoreDevice-Gerätedetails erfolgreich gelesen, Netzwerk-Tunnel und Pairing anschließend bestätigt. Signatur lokal geprüft, App als Update installiert, Normalstart, Debug-Aufruf und erneuter Normalstart erfolgreich. | OBSERVED |
| OCR findet zwei vorgegebene Fakten | Synthetisches Dokument, physischer App-Debugpfad: vier Zeilen, zwei Auszüge, beide Fakten getroffen. | OBSERVED |
| Nativer Diagnoseagent erstellt lokalen Bericht | Vier Modellschritte: Status, Fähigkeiten, Modellverfügbarkeit, Abschluss. Bericht vorbereitet. | OBSERVED |
| Lokale Antwort gehört zum Auftrag | Synthetischer Debug-Austausch, Receipt im eigenen App-Container unabhängig ausgelesen: Rundlauf erfolgreich, Testauftrag bereinigt. Kein Aufruf externer KI oder System-Intent. | OBSERVED |
| App-Vorschau aus lokalem MCP | Eigener Adapter, Modus preview, physische Vorschau bestätigt. AX-Adapter meldete command-did-not-complete. MobileCLI fand kein reales Ziel. iPhone Mirroring über Computer Use lieferte Timeout. | OBSERVED / NOT_AVAILABLE |
| System registriert passende Metadaten | 16 Aktionen in extract.actionsdata des signierten Builds. Beide Factory-Kandidaten erzeugt und mit Apple signiert. Vorhandener Agent Result auf dem Mac erhalten. Status-Loop im regulären Apple-Dialog hinzugefügt und per CLI in Mac-Mediathek bestätigt. iCloud-Dateikopie bytegleich, Upload unbestätigt. | AUTOMATED / OBSERVED (Mac) |
| Zweimal Status-Loop mit frischem Abschluss | Nativer UI-Probe: Journalbasis bekannt, Kurzbefehle-App erkannt, Gruppe nicht identifiziert, kein Tap. Anschließend ein gezielter Apple-URL-Aufruf des importierten Status-Kurzbefehls bei vorher geprüftem Journal; Dispatch angenommen, kein frischer Abschluss im Beobachtungsfenster. Keine Wiederholung. | ASSUMED (Ausgang ungeklärt) |
| Siri, sichtbares Agent Result, Rückgabe zum ursprünglichen Chat | Weder ein gesprochener Aufruf noch zwei frische sichtbare Abschlüsse oder eine konversationsgebundene Rückgabe nachgewiesen. HTTPS-Relay bindet an 127.0.0.1 und prüft zusätzlich Peer und Host. | ASSUMED |
| Mac- und Internet-unabhängiger Dauerbetrieb | Alle heutigen physischen Läufe nutzten Mac-Instrumentierung. Offline-Diktat mit echtem deutschen Sprachsignal, TTS, Mikrofon-/Audio-Unterbrechung, physische Freigaben und Workspace-Notizen ohne Mac bleiben offen. | ASSUMED |
| Quell- und Vertragsprüfungen | Struktur und iOS-Baseline erfolgreich, validation_summary ausgeführt, Swift-Build erfolgreich, 356 Swift-Tests grün, 23 Readiness- und 19 Shortcut-Fixturetests grün. iphone-connect: 236 grün, 1 übersprungen; umfasst lokale Relay- und MCP-Verträge. | AUTOMATED |
| Repository-Gates | #436 Checks beim Abruf grün. #433 Simulator-CI scheiterte beim von launch() ausgelösten Beenden des vorherigen App-Prozesses vor der Handoff-Prüfung. System-Diagnose-Intent in demselben Job bestanden. #286 und #287 offen. | FAILED (#433 CI) |
| Separater Controller und Abnahmeprüfung | afce18b und 6c9daf9 sind keine Vorfahren dieses Builds. Neun Abnahme-Gate-Tests auf afce18b bestanden. Controller nicht Bestandteil der physischen Abnahme. | AUTOMATED / ASSUMED |
| Autonomer Mac-Worker | Ollama installiert, Server beim Abruf nicht aktiv. Drei lokale 4B-Manifeste sichtbar. Der für #350 vorgesehene Worker-Startpfad in Mac-book-neo#51 war noch offen. Kein manueller Ersatzlauf für den autonomen Issue-Auftrag. | NOT_AVAILABLE |

## Modellmessungen im installierten Lab

Elf frische Prozesse, seriell, je drei identische kurze synthetische Eingaben, native Integritäts- und Ressourcenprüfung, null Werkzeugaktionen. Alle 33 Anfragen abgeschlossen. Status OBSERVED. Messwerte aus streng validierten RESOURCE_V1-Receipts. Prozess-Allowance bedeutet das von iOS gemeldete Prozessbudget. Die Spalte Peak ist eine Stichprobe des App-Footprints. Die Systemmodellkosten von Apple sind darin nicht vollständig enthalten.

| Kandidat | Laden ms | Lauf ms | Tokens | Peak MB | Budget Start / Ende MB | Thermal max |
|---|---:|---:|---:|---:|---:|---|
| apple | – | 4133 | – | 17 | 3528 / 3523 | nominal |
| qwen3text4b | 1101 | 8278 | 164 | 2551 | 3528 / 1144 | nominal |
| qwen2b | 1525 | 5410 | 188 | 1353 | 3528 / 2274 | nominal |
| qwen35 | 1473 | 3970 | 192 | 705 | 3528 / 2909 | nominal |
| qwen3 | 710 | 2613 | 183 | 592 | 3528 / 3064 | nominal |
| lfm12 | 406 | 1931 | 114 | 842 | 3527 / 2774 | nominal |
| minicpm5 | 760 | 2574 | 183 | 811 | 3528 / 2816 | nominal |
| lfm | 363 | 1020 | 116 | 387 | 3528 / 3208 | nominal |
| granite350 | 527 | 2641 | 125 | 382 | 3528 / 3233 | nominal |
| smol135 | 245 | 2284 | 192 | 205 | 3528 / 3391 | nominal |
| falcon90 | 187 | 3513 | 192 | 139 | 3528 / 3420 | nominal |

Qwen3 4B separater Exact-Match-Smoke: 3/3, Laden 930 ms, Fälle 376/204/377 ms, Thermal nominal. Die Ressourcenmessung bewertet keine allgemeine Modellqualität. Zeit bis zum ersten Token, reine Dekodierrate, Energie, Temperatur in Grad und Freigabe nach dem Entladen wurden nicht gemessen. Keine neuen Gewichte geladen oder heruntergeladen außer dem Laden vorhandener Gewichte zur Inferenz.

Der tatsächlich verbundene private Handoff-Connector lieferte für diagnostics einen manuellen iPhone-Link mit awaiting-owner und actionExecuted=false. Dieser Lauf war ein Connector-Aufruf aus Codex. Die Rückgabe in einen Chat der ChatGPT-iPhone-App bleibt offen.

Die Simulator-Korrektur verwendet activate() im Warmstart-Handoff-Test, schließt eine gegebenenfalls verbliebene Vorschau und prüft vor dem URL-Aufruf die Abwesenheit der Zielschaltfläche. Alle bisherigen Handoff-Assertions bleiben erhalten. Der lokale Zweitestlauf wurde wegen hoher Hostlast und über 5 GB belegtem Swap beendet. Die korrigierte Prüfung benötigt erfolgreiche CI auf dem neuen Head.


## Chat-Fortsetzung – Zusatzbeobachtungen

- Der Besitzer bestätigte, dass der signierte Status-Loop-Kandidat „iGentic Status-Loop Zwei-Schritt Test“ selbst importiert werden soll. Der Apple-Kurzbefehle-Dialog wurde mit Computer Use geöffnet und „Add Shortcut“ ausgewählt. Die anschließende Mac-Mediathek führte den Kurzbefehl unter „All Shortcuts“ neben dem vorhandenen „iGentic Agent Result“. Damit ist der Mac-Import nachgewiesen. Die iCloud-Statusabfrage meldete weiterhin keinen bestätigten Upload. Eine iPhone-Synchronisierung folgt daraus nicht.
- Der Agent-Result-Test wurde einmalig über die Apple-URL an Kurzbefehle auf dem physischen iPhone übergeben. Ein unabhängiger Lesezugriff auf das App-Journal fand danach eine neue Auftrags-ID und einen abgeschlossenen Vier-Schritt-Lauf. Mehrere AX-Beobachtungen während des Laufs zeigten diese ID nicht als sichtbaren Text. Sichtbarkeit des Ergebnisses für den Nutzer bleibt daher offen.
- Der Status-Loop-Kurzbefehl wurde separat über seine Apple-URL einmal aufgerufen. Der Dispatch wurde angenommen, aber innerhalb des begrenzten Beobachtungsfensters entstand kein nachweisbar neuer abgeschlossener Statusauftrag. Der Run wurde nicht wiederholt. Ein weiterer Versuch desselben installierten Agent-Result-Kurzbefehls erzeugte ebenfalls einen frischen abgeschlossenen Auftrag. Das belegt den nativen Agent-Result-Pfad, nicht die Verkettung der fünf Aktionen des Status-Loop-Generators.
- Der Mac zeigte in der Kurzbefehle-Mediathek zehn Einträge, darunter beide iGentic-Kurzbefehle. Die physischen Kurzbefehle wurden von den verfügbaren Adaptern nicht identifiziert. Ein Aufruf des iGentic Status-Loop und ein unabhängiger Journalabschluss mit passender Auftrags-ID bleiben unerreicht.
- Computer Use konnte iPhone Mirroring nicht innerhalb des Tool-Zeitlimits öffnen. Ein nachfolgender CoreDevice-Screenshot wurde aufgenommen, lieferte der lokal erstellten eingeschränkten Texterkennung jedoch keine eindeutigen Statusmeldungen. Der lokale AX-Adapter konnte die Systemoberfläche zeitweise lesen. Er meldete eine Ansicht des iGentic-Kurzbefehlseintrags, aber keinen verständlichen Nachweis, ob eine Aktion fehlte oder die Synchronisierung ausstand. Es wurde kein Bildschirmdialog bestätigt oder umgangen.
- Nach den Modellläufen lag der Swap-Verbrauch des Macs bei rund 5,2 GiB von 6 GiB, mit zeitweise hoher Hostlast. Der ressourcenintensive lokale Simulator-Neulauf wurde beendet. Der asynchrone Simulator-CI-Job für #433 lief beim Abruf weiter. Auf dem neuen Head liegt deshalb noch kein CI-Abschluss vor.
- Der bestehende Agent-Result-Kurzbefehl enthält eine „Unknown Action“ aus dem nicht passenden lokalen Shortcuts-Editor. Der native Apple-App-Intent wurde auf dem iPhone dennoch durch den Kurzbefehl ausgeführt und sein Journal unabhängig geprüft. Die Mac-Editoransicht allein entscheidet nicht über die iPhone-Ausführung.

**Zusätzlicher Abschlussstatus:** Physischer Agent-Result-Auftrag: OBSERVED, abgeschlossen, vier Journal-Schritte. Sichtbare Ausgabe: UNKNOWN. Status-Loop-Mac-Import: OBSERVED. Status-Loop-Start auf iPhone: UNKNOWN, kein frischer Abschluss. iCloud-Upload: nicht verifiziert. Siri: nicht getestet. Simulator-CI-Fix für #433: beim letzten Live-Abruf noch laufend.

## Installation der zwei App-Varianten – 28.11.2026

**Quellstand:** PR #436 stand live auf `9d74ee52935ed94f755cc7a497a86c25c625e970` gegen `main`. Die fünf vom Besitzer angegebenen Commits bilden eine lückenlose Folge direkt nach diesem Head. Getestet wurde der resultierende Stand `f34199a445988d4fc75ffc2409a1510530dc98b1` in einem separaten detached Worktree. Die fünf Commits wurden nicht in PR #436 gemergt oder gepusht.

| Prüfung | Ergebnis | Status |
|---|---|---|
| PR #436 Checks am Ausgangshead | Alle gelisteten Checks bestanden, einschließlich Simulator-UI und optionalem unsigned MLX-Build. Diese CI bezog sich auf den früheren Head. | AUTOMATED, älterer SHA |
| Basis-App Build | Xcode 27.2, physisches iPhone-Ziel, vorhandene lokale Apple-Entwicklungssignierung. Build und Codesignatur erfolgreich. Bundle `de.bos.neoagent.igenticdiagnostics`, Version 0.1 (1), 8,6 MB. | AUTOMATED |
| Basis-App Installation und Start | Über CoreDevice WLAN-Tunnel als Update installiert und gestartet. Vorhandene Modell-Lab-App blieb vorhanden. | OBSERVED |
| MLX Projektgenerator | `python3 scripts/prepare_native_mlx_preview.py` erzeugte das isolierte Preview-Projekt. Generator-Fixtures 3/3 bestanden. Eigene Bundle-ID `de.bos.neoagent.igenticdiagnostics.mlxpreview`, URL-Schema der Basis-App nicht übernommen. | AUTOMATED |
| MLX Preview Build | Lokaler Xcode-iPhoneOS-Build mit nativen MLX- und Metal-Abhängigkeiten. Build und Codesignatur mit vorhandenem lokalen Entwicklungsteam erfolgreich. App-Größe 83 MB. Version 0.1 (1). | AUTOMATED |
| MLX Preview Installation und Start | Als getrennte App über CoreDevice installiert. Prozessstart erfolgreich. Basis-App, Preview und bestehendes Model Lab waren anschließend parallel in der App-Liste vorhanden. | OBSERVED |
| WLAN-Verbindung | Nach Installationen CoreDevice-Details erneut lesbar. Transport `localNetwork`, Tunnel `connected`. WLAN blieb aktiv. | OBSERVED |
| Swift Suite | `swift test --jobs 2`: 374 Tests, 0 Fehler. `swift build --jobs 2` erfolgreich. SwiftPM erzeugte `ios/.build` im Checkout, was den Repo-Strukturvalidator zunächst scheitern ließ. Das lokale Build-Artefakt wurde entfernt. Finale Struktur- und iOS-27-Prüfungen bestanden. | AUTOMATED |
| Python und Shortcut-Fixtures | Skript-Suite 271 Tests bestanden. Shortcut-Fixtures 19 Tests bestanden. | AUTOMATED |
| Verifizierte Qwen3 0.6B Gewichte | Das App-Manifest erwartet neun exakt gepinnte Dateien mit einem Gewicht von 335450584 Bytes. In den untersuchten lokalen Modell-Lab- und Entwicklungsablagen wurde kein vollständiger passender Artefakt gefunden. Keine Gewichte importiert oder heruntergeladen. | NOT_AVAILABLE |
| Inferenz in den neuen zwei App-Builds | Builds gestartet, aber Apple Foundation Models und Qwen-MLX-Inferenz in diesen neuen Bundle-IDs nicht separat ausgeführt. Vorhandene physische MLX-Messungen gehören dem separat installierten Model Lab. | NOT RUN |
| XCTest/XCUITest am neuen kombinierten Head | Nicht erneut ausgeführt. Live-CI des PR gilt für den früheren Head. | NOT RUN |
| Siri, Shortcut-Sync, vollständiger Offline-Test | In diesem Installationslauf nicht erneut verifiziert. | NOT RUN |

Der MLX Preview Build kompilierte den MLX Stack lokal und benötigte mehrere Minuten. Xcode-Paketquellen lagen separat unter `/tmp/igentic-f34199-build`. Es wurden keine Modellgewichte geladen oder heruntergeladen.


## Physische Fortsetzung – 28. November 2026, nach Installationsprüfung

**Testbasis:** iPhone Air, iOS 27.2.1, Xcode Device Hub zur sichtbaren Bedienung und CoreDevice über WLAN zum unabhängigen App-Container-Lesen. Die bereits installierten Apps wurden nicht deinstalliert. WLAN blieb während der Prüfungen aktiv. App Build 1; dieser Lauf hat keinen neuen Build erzeugt. Die native Testhistorie wurde nach einem kontrollierten App-Neustart erneut aus dem App-Container gelesen. Keine Modellgewichte wurden heruntergeladen oder auf das iPhone kopiert.

| Prüfung | Erwartung / Beobachtung | Status |
|---|---|---|
| Foundation Models in Basis-App | Über die sichtbare iPhone-Oberfläche im Model Center „Apple Foundation Models lokal testen“ einmal gestartet. UI zeigte „lokale Diagnose abgeschlossen, vier bestätigte Schritte“; Agent Home zeigte danach einen abgeschlossenen Auftrag. Vorher/Nachher-Journal unabhängig aus dem App-Container gelesen: neue Auftragsidentität, Status completed, vier erwartete Schritte (Status, Fähigkeiten, Modellbereitschaft, Abschluss). Kein Cloud-Fallback wurde verwendet. | PASS – physisch beobachtet und Journal unabhängig geprüft |
| Offline-Testlabor, Lauf 1 und 2 | Zwei nach jeweils sichtbarem Abschluss getrennt gestartete iOS-Läufe; UI zeigte für beide 6/6 bestanden. Historien-JSON mit vorhandenem Analyzer geprüft: je sechs Fälle navigation, ambiguousNavigation, resourceStop, journalFixture, rejectedProposal, deviceDiagnostic bestanden; null fehlgeschlagen oder nicht verfügbar. | PASS – physisch beobachtet und Bericht analysiert |
| Historie nach App-Neustart | Basis-App kontrolliert beendet und neu gestartet; Testlabor erneut geöffnet. Beide getrennten 6/6-Berichte waren weiter sichtbar. Ein erneuter unabhängiger Container-Export bestätigte zwei unterschiedliche Lauf-IDs und denselben vollständigen Satz von sechs bestandenen Fällen pro Lauf. | PASS – Wiederöffnung nach Neustart |
| JSON-Bericht teilen | Schaltfläche „JSON-Bericht teilen“ war sichtbar. Der Tap über Device Hub öffnete kein erkennbares iOS-Teilenblatt; kein Ziel ausgewählt und keine Daten versandt. | UNKNOWN – Teilenblatt nicht nachgewiesen |
| MLX-Preview starten | Separat installierte Bundle-Variante startete über CoreDevice und zeigte ihre Erstkonfiguration. Danach war die Navigation zur spezifischen Modellprüfung nicht eindeutig: die sichtbare Ansicht wechselte in generische Agent-/Explore-Prototypansichten. | PASS – App-Start; BLOCKED – Modellprüfung über UI nicht erreicht |
| Qwen-Artefaktprüfung auf Mac | Exaktes lokales mlx-community/Qwen3-0.6B-4bit-Artefakt der gepinnten Revision wurde ohne Download geprüft. HF-Cache-Symlink-Einträge wurden vom vorhandenen Prüfer abgelehnt; eine lokale temporäre Prüfung regulärer, aus den vorhandenen Blobs kopierter Dateien verifizierte danach neun Dateien und insgesamt 351383618 Bytes. Keine Modellgewichte wurden in eine App importiert. | PASS – nur lokale Quelldatei-Prüfung; iPhone-Import NOT TESTED |
| Qwen-Inferenz in MLX-Preview | Auf dem iPhone keine Gewichte importiert; daher keine Inferenz, keine Laufzeit-/RAM-/Thermal-Messung und kein erneuter Inferenzlauf. Die getrennte frühere Model-Lab-Messung ist kein Ersatznachweis. | NOT_TESTED |
| Device Hub / CoreDevice | Sichtbare physische iPhone-Oberfläche ließ sich über Xcode Device Hub bedienen. App-Container-Berichte ließen sich über CoreDevice lesen. iGentic-eigene Legacy-Kommandos für WLAN/Screenshot/AX lieferten zuvor jeweils command-did-not-complete; nach drei gleichen Adapterfehlern nicht wiederholt. | PASS – Device Hub/CoreDevice; BLOCKED – Legacy-Adapter |

**Grenzen und Nacharbeit:** Der Qwen-Import in die MLX-Preview erfordert einen unterstützten Importpfad und eine bestätigte Gerätespeicherreserve von mindestens 418492482 Bytes; beides wurde in diesem Lauf nicht nachgewiesen. Foundation Models wurden einmal mit der nativen Diagnose erfolgreich ausgeführt; deutsche/englische Vergleichsfälle, Klassifikation, Dokumentenauswahl, Abbruch sowie numerische Laufzeit- und Speicherwerte sind weiterhin nicht getestet. Kein physischer Siri-/Kurzbefehls-Start, ChatGPT-Account-Aufruf oder konversationsgebundener Ergebnisrückweg wurde in diesem Lauf ausgeführt. Das Offline-Testlabor deckt seine sechs eingebauten Selbsttests ab, nicht alle nativen App-Funktionen.

**Sicherheits- und Datenschutzgrenzen:** ausschließlich synthetische Selbsttests; keine privaten Inhalte, Rohjournale, Lauf-IDs, Gerätekennungen oder Screenshots in diesen Bericht übernommen. Keine WLAN-/Systemeinstellung geändert, keine App gelöscht, keine kostenpflichtige API und kein Modelldownload verwendet.


### MLX-Preview Qwen-Gate – physischer Folgetest

Nach dem obigen Bericht wurde die MLX-Preview erneut sichtbar über Xcode Device Hub bedient. „Installiertes Artefakt erneut prüfen“ zeigte auf dem physischen Gerät „Kein Modell im App-Speicher vorhanden.“ Der Qwen-Diagnoseknopf wurde einmal ausgelöst; die App meldete „Lokale Diagnose nicht bestätigt. Prüfe Modell, Ressourcen und Auftragsstatus.“ Es startete keine Inferenz und kein Download. Dieser kontrollierte Block ist ein **PASS für das fehlendes-Modell-Sicherheitsverhalten**, kein Nachweis einer Qwen-Installation oder -Inferenz. App-Daten, Bundle-Trennung und Modell-Lab blieben erhalten.


### Qwen-Preview: kontrollierte Ablehnung ohne Modell

Die vorherige Qwen-Diagnoseaktion erzeugte in der physischen MLX-Preview die Meldung „Lokale Diagnose nicht bestätigt. Prüfe Modell, Ressourcen und Auftragsstatus.“ Es folgte kein Download und keine Inferenz. Diese UI-Beobachtung ergänzt den bestätigten Zustand „Kein Modell im App-Speicher vorhanden.“ Der freie Gerätespeicher wurde nicht zuverlässig ausgelesen; daher wurde kein Modellordner übertragen/importiert. Status: **PASS** für die sichere Ablehnung, **NOT_TESTED** für Gerätespeicher, Import und Qwen-Inferenz.

### Source/Linux follow-up — capacity preflight, no new physical observation

The live draft PR #436 head at review start was `ab0c4789ef9d8332c032b0588f26e5d30cbb9ff4`. Existing physical results remain attributed to the installed `f34199a` source. The Mac development connection was unavailable; no new device action or local Mac file access was performed.

- PASS (Linux, focused): added a read-only model-import capacity helper and four synthetic Swift tests; exact threshold 418492482 bytes, invalid requirements, no directory creation, existing file/symlink rejection and non-file URL rejection. Tested the two new Swift files with Swift 6.2.1 in an isolated older ZIP checkout, not a full exact-head build. The new UI entry and shared importer threshold require combined Xcode/CI validation.
- BLOCKED (physical): live free capacity, current local model file hashes, transfer through the supported Files picker, import and Qwen inference. No device action repeated. The prior missing-model safety result remains PASS, not inference.
- NOT_TESTED in this follow-up: JSON share sheet, additional native tools, App Intents, Shortcuts, Siri, ChatGPT account execution and same-conversation return, full radio-off acceptance. Previous Apple diagnosis and two 6/6 test reports remain historical physical PASS.

No private paths, raw journals, device IDs or screenshots published. No downloads, app removal, network or account changes.

### Native integration follow-up — PR #436 head `bbc88d2`

The following checks were run against exact source commit `bbc88d2915e251afa45efdfb745b5860642cfcc0` in an isolated clean worktree. Results from the previously installed device build are called out separately; the current source could not be installed because this Xcode has no authenticated developer account for the configured team.

| Check | Result | Status |
|---|---|---|
| Repository structure, iOS 27 baseline, validation summary | All three repository validation scripts completed successfully. | PASS – local source |
| iPhone readiness test suite | 23 Python tests passed. | PASS – local automated |
| Swift package | `swift test --jobs 2`: 378 tests passed; `swift build --jobs 2`: succeeded. | PASS – local automated |
| Ollama local-output probe | 10 tests passed. The opt-in inference probe reported `skipped_opt_in_required`; Ollama was not running, so no inference or autonomous worker lifecycle was tested. | PASS – probe tests; NOT_TESTED – inference |
| Qwen MLX host probe | 9 tests passed. The run probe reported `local_runtime_unavailable`; the exact local model artifact was present and its nine files / 351383618 bytes matched the pinned hashes, but Python `mlx_lm` was unavailable. No inference or download occurred. | PASS – artifact integrity and probe tests; BLOCKED – host inference |
| Simulator UI | Six UI tests passed on the exact source commit. | PASS – simulator |
| System App Intents | Five tests passed after using local simulator signing. The earlier unsigned run failed with AppIntentsTesting Code 803 (“Customer build”); it was a test-signing configuration failure. | PASS – simulator signed tests |
| Current signed physical app build | Build could not be provisioned: Xcode had no signed-in developer account for the configured team and no matching local profile. Existing installed app variants and data were preserved; no reinstall was attempted. | BLOCKED – Apple account/profile |
| Installed physical build identity | The installed iGentic / MLX Preview binaries report version 0.1 build 1, but their source SHA was not independently established as `bbc88d2`. | UNKNOWN – source attribution |
| Apple Foundation Models diagnostic | On the already-installed MLX Preview, the visible UI reported a completed four-step local diagnostic; an independent container journal read confirmed a completed four-step record. This is a physical observation of the installed build, not an exact-`bbc88d2` acceptance result. | OBSERVED – installed build; exact source NOT_TESTED |
| Qwen status on device | The installed preview reported no model in app storage. No import, inference, or model download was performed. | PASS – missing-model guard; NOT_TESTED – inference |
| Physical Status-Loop shortcut | The shortcut was present and launched. iOS unexpectedly prompted for “Auftrags-ID”; a synthetic manual ID was entered once. The app returned `taskMismatch`. An independent journal read confirmed a task remained at `awaitingStatus`, with no status read or completion. The action was not replayed. | FAIL – installed shortcut parameter binding; incomplete task retained |
| Status-Loop generator correction | The task ID output was encoded as a text token for the AppIntent's String parameter. Regression coverage now checks the exact token and output UUID. All 9 status-loop factory tests passed. This source fix has not yet been installed or physically retested. | PASS – local regression test; physical retest NOT_TESTED |
| Siri / ChatGPT same-conversation return / offline radios | Not exercised in this follow-up. | NOT_TESTED |

The physical shortcut failure is consistent with the generator attaching an output object where a text parameter is required: iOS fell back to asking for a manual identifier, which did not match the persisted task. The existing open journal task was preserved and no second start was attempted. The corrected generator is staged for the existing PR; an Apple developer account/profile is required to sign and import the corrected build/shortcut for a physical confirmation. No credentials, team identifiers, journal IDs or raw device output are included here.

### Linux/GitHub continuation — Status-Loop recovery, 28.11.2026

Reviewed exact live Draft head `7ccdd09cf1502cd8b93adb2e806500101d04e00a`. Hosted checks at review: 15 success, 1 neutral aggregate CodeQL, 3 running (MLX unsigned build, simulator, Swift CodeQL); no failed checks. These are source/host checks, not device identity or signed installation evidence.

- PASS — local shortcut fixtures: 19/19, including the corrected text-token binding; both updated factory/test files match the exact live Git blob hashes.
- PASS — focused Linux Swift 6.2.1 status-store suite: 20/20 including new regression reproducing the physical mismatch sequence. The original store and original test file match the live Git blob hashes. Executed using the supplied older ZIP with the focused test addition; not a new whole-tree exact-head suite. Wrong task ID leaves journal bytes unchanged and invokes no reader; a pending task blocks a second start; owner refresh at TTL persists expiry; late old ID cannot read; fresh correlated task reads once and finishes in a separate store invocation.
- PASS — hosted plugin workflow 46182155216; a new offline npm artifact was listed (ID 15277668092, nonexpired). Not downloaded or independently installed in this follow-up.
- BLOCKED — physical install/signing; no Mac account, iPhone, local model runtime or signing state was changed in this Linux follow-up. No new physical run, Qwen inference or model download.

**Owner-supported recovery before any new physical Status-Loop:** On the same installed app variant that owns the pending journal, open KI-Loop einrichten → Lokaler Status-Loop → Status-Loop-Zustand lokal prüfen. The source store uses a five-minute TTL from task creation; an idle `awaitingStatus` task becomes durably `expired` on refresh after TTL. Verify the displayed stage and independent journal, without copying private IDs into GitHub. This is expiry, not a successful status read. Do not retry the old ID, delete/edit the journal, change the clock, or launch another loop while the state remains pending or unreadable. If the stage is `readAttempted`, treat it as uncertain and stop; do not infer expiry or replay from the test above. The installed binary identity and actual device state remain unverified.

**Signing gate:** On the authorized Mac, owner signs into Xcode Settings → Accounts with an Apple Account authorized for the configured team, then verifies the existing bundle identifiers and Signing & Capabilities team/profile. Only proceed with the intended app update if valid signing/provisioning and supported device access are available. Preserve existing app data; do not switch teams or bundle identifiers merely to bypass provisioning. Re-import the corrected signed Shortcut only through supported Apple UI with owner consent. After confirmed recovery and valid installation/import, run exactly one corrected loop, verify correlated completion independently, and only then consider a second run. If a manual task-ID prompt appears again, cancel and inspect rather than enter an invented ID.

No private IDs, credentials, raw journal content, or personal data recorded.

### Linux follow-up — status clock rollback and repeatable npm supply

Live integration head `7ccdd09cf1502cd8b93adb2e806500101d04e00a`: native unsigned MLX Preview, both Swift package lanes, unsigned iPhoneOS build, plugin and other checks passed. Last review showed 16 successful checks, one neutral CodeQL aggregate and two running (simulator UI and Swift CodeQL). No failed checks observed. No new physical action or signed install.

- Source regression: the existing store only rejected post-read time values before task creation or beyond TTL. A synthetic read at age 30 seconds with a rollback to 29 seconds incorrectly exported success in both direct and two-step modes. Six assertions failed on the original code. Require post-read age >= pre-read age. Focused Swift Linux suite 21/21 passed after correction, including the previous recovery regression; original store and original tests verified against GitHub hashes. This is a focused run on the supplied older ZIP plus targeted changes, not a fresh full exact-head build. No journal format or recovery policy change; uncertain read marker remains persisted and old ID cannot read again.
- GitHub artifact 15277668092 (reviewed source head 7ccdd09, PR test-merge source 2923e77fffbff92a62250705b5dbd4770780ea5e): trusted SHA-256, inner archive digest, lockfile digest and safe cache entries verified. 103 npm packages installed offline from 566 archive entries on Linux x64; Node 22.16.0. Lockfile Git blob matched reviewed head. The plugin source has not changed since supplied ZIP (README and workflow only); actual Swift policy executable compiled locally. 235 non-browser Node tests passed, zero failures, one platform-specific skip; browser test deliberately excluded locally, hosted plugin workflow passed. Fixture MCP smoke passed (16 tools, verified fixture receipt; no device claim). Default smoke without fixture reports deviceUnavailable on Linux, as expected. All 19 Shortcut fixtures and repo structure passed.
- Previously tested offline cache restore helper and its tests are preserved by combining disjoint Git histories. The new artifact was restored through an independent local verification script, not a new invocation of that helper. Current native CI remains in flight; no new branch or main merge.

Physical recovery, signing, Qwen runtime and Siri/ChatGPT return remain unverified/blocked as described above. No model downloads, account changes, raw journals or personal data.

### Linux follow-up — check deadline before native read

- Reproduced an additional boundary case in the status shortcut store: an expiry, rollback or NaN after the durable read-attempt checkpoint but before native status reading still invoked the reader on the previous candidate. Six assertions failed. Added a deadline and nondecreasing-clock check immediately before native reading and compare the post-read age with that sample. The conservative persisted readAttempted state is retained; no journal format change or speculative replay.
- Swift Linux 6.2.1: focused 22/22 status-store tests and whole supplied ZIP-based package suite 643/643 pass, repository structure pass. This is the original older ZIP plus targeted status-store and shortcut changes, not a clean build of the entire new integration tree. Both corrected Swift blob hashes match the GitHub commit 81bb18a5d5fadb4dae16cc8b8065f9b47e96f27b.
- Restored the actual GitHub npm artifact 15277668092 through the exact prepared restore helper, with both helper/test blob hashes verified. All three restore regression methods pass; fresh offline npm ci installed 103 packages successfully. No network package downloads. This complements the prior 235 non-browser plugin tests; it is not a new whole plugin test run.
- Direct GitHub source ZIP transfer from the local Linux container failed at DNS resolution. GitHub connector remains usable. A current complete ZIP would enable exact-candidate whole-tree local verification.
- Live PR head at review: 7ccdd09cf1502cd8b93adb2e806500101d04e00a; check counts {"neutral":1,"success":16,"in_progress":2}. Simulator system acceptance and Swift CodeQL must not be inferred from earlier runs. No hardware run, signing changes, model downloads, journal editing or Main merge.

### Offline product improvement and exact GitHub artifact follow-up

The prior integrated head c8cd3516091bbe8bcf6dee2b3ea847f52be21832 had 19/19 hosted checks successful. Advanced the existing Draft #436 by verified nonforce fast-forward to 8163e71aca21e903c694eba9a2ec635127b732cd. Main remains unchanged.

- MemoryStore: enforced 128 entries per scope, 128 UTF-8 bytes per key, 8192 per value, 131072 total key/value bytes per scope; rejects oversize/capacity writes, preserves existing records on rejection, separate session/task limits. Nonthrowing seed initialization skips inadmissible entries. No heap-size claim, no change to policy authority. 16 focused memory/kernel tests pass.
- Workspace: explicit literal/all-terms modes; bounded local Unicode token matching across lines, up to 8 distinct terms, stable rank by matching lines then name. No external inference, no snippets returned automatically, existing literal default preserved. 12 search tests pass, including read-only real workspace and invalid scopes. SwiftUI mode picker awaits native CI/device confirmation.
- Tiny Decision V1: 112 synthetic training samples, 1895 features, 47561 bytes serialized. On already-known but frozen 36-case challenge, V0 16 correct/3 wrong non-clarify versus V1 17/2; both misroute 2/4 out-of-scope requests. This is not a new blind holdout. No production admission or tool execution. 16 tiny-model test methods pass.
- Exact full-tree local candidate: all 794 tracked files/modes matched Git tree f4c9c4d822d6d53dc98e595abaafb37ee23632ba. Swift Linux 6.2.1 660/660 tests. Hosted source artifact 15278589575, SHA-256 a6618c1b9bad3d4a329a9ec533b359d8ff544392962ede0523e27388b6293f7a, successfully downloaded and restored independently against exact commit/tree; 794 files. No further manual source ZIP needed for this head. Exact npm artifact 15279552690 also restored and 103 packages installed offline. Python 290 script tests plus 67 separately rerun root/shortcut/autonomy tests = 357 successful; one combined invocation timed out after completed script suite, remaining modules individually green. Node with same-tree Swift policy: 236 pass, zero failures, one browser test deliberately skipped locally. Hosted plugin job success includes browser check. Structure and dashboard rebuild pass. Source export/import tests 7/7. No physical device or inference from a language model in this follow-up.
- Current hosted CI is NOT fully green. CodeQL aggregate run 141106131974 reports one high new alert and missing default Swift configuration while actual Swift analysis remains in progress. Detailed annotation/code-scanning endpoints are not exposed by the available connector; job logs do not identify alert location. Do not dismiss or assume false positive; obtain rule/path and fix or verify in context. No new release or device admission.
- AuditLog retention remains unchanged: a bounded observational history must expose any truncation and must not silently discard security-relevant audit events or replace durable journals. PDF/text ingestion, qualified provider lifecycle and physical workflow gates remain open.

Physical next gate: resolve security/CI, restore valid Apple signing for the same bundle/team, preserve existing data, verify expired state of the earlier awaitingStatus journal via supported owner refresh before any new Status-Loop; if uncertain read, do not replay. Then signed exact-head app update, one corrected shortcut run with independent matching completion, then a second distinct run; test explicit local workspace phrase/all-terms search after restart and network-off, and separately verify resident Qwen artifact/import/runtime before any inference. No physical action or downloads performed; no main merge, credentials, device IDs or private journal contents published.

### Offline follow-up — workspace capacity and resolved archive destinations

Reviewed live Draft head 8163e71aca21e903c694eba9a2ec635127b732cd. Used its previously verified hosted source artifact 15278589575 as the local baseline.

- Workspace creation could exceed its own search limits (64 notes or 128 immediate directory entries). Two regression methods produced seven failed assertions before correction. Reused the bounded search inventory at creation; reject a new note at capacity, allow updating existing notes, no automatic deletion. This is the existing single-owner foreground safeguard, not a multiprocess transaction. At capacity there is still no owner-facing note deletion path. 32 focused workspace tests pass; full Linux Swift suite 662/662 passes. Exact corrected source/test hashes match commit 2c44d0c34396a296da0a5f5793bfd576cb714a29.
- In both source and npm restore helpers, a synthetic redirected child directory installed after root creation allowed writing outside the intended destination. Both new regression methods failed before correction. Now compare the resolved destination with the intended canonical path and reject escapes or aliases before writing. This is additional defense in a newly created private root, not protection against arbitrary concurrent same-user filesystem changes. 9/9 restore tests and 8/8 source export/restore tests pass (5 overlapping, 12 distinct). Actual source artifact 15278589575 restored 794 files with exact tree f4c9c4d822d6d53dc98e595abaafb37ee23632ba; actual npm artifact 15279552690 restored, 103 packages installed with npm ci offline. Structure pass. All four corrected Python blobs match commit 32ca46b075de638456383132d69a2ec1d8702833.
- CodeQL aggregate for 8163e71 reports one high alert and a missing Swift configuration while Swift analysis is running; detail endpoints are unavailable to this connector. The corrections above address independently reproduced defects. They are not confirmed to resolve that specific alert. Fresh scan and exact alert review remain required. Do not dismiss the alert or admit the build to release based on unit tests.
- No physical device action, model download, signing/account changes, remote desktop, main merge or private data. Audit retention, explicit note deletion, document ingestion, provider lifecycle and physical gates remain open.
