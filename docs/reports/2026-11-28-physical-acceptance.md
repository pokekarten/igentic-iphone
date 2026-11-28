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
