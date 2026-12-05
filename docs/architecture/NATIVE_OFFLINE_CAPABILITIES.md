# Native offline capabilities — 2026-11-28

The local app is the product. Siri, ChatGPT, MCP, a Mac and remote services are optional. A platform feature is not an implemented iGentic tool and a Linux test is not a physical acceptance result.

| Domain | Local capability and conditions | iGentic status / next step |
|---|---|---|
| Device | Battery, low power, OS, available storage, thermal state, torch; public API and owner action | Implemented; physical torch and offline acceptance open |
| Text and knowledge | App-owned notes, deterministic search, PDFKit for local PDFs, selected files | Notes implemented; bounded literal note-search; PDF/file imports next |
| Photos and vision | Local assets or camera with permission; Vision OCR, barcodes, image analysis | OCR physically observed in debug; model-free document task integrated in #436, physical gate open; camera/barcodes not integrated |
| Audio | Local speech recognition only if supported and resources installed, TTS, recording with consent | Dictation/TTS implemented; airplane-mode test open |
| Models | SystemLanguageModel if available; app-owned downloaded models, Core ML/MLX as applicable | Separate Model Lab physically measured; actual product provider integration/qualification open |
| Organizer | EventKit reminders/calendar; local records and applicable authorization, remote account sync may require network | Reminder editor implemented; calendar not yet integrated |
| Time | Local time, timers and local notifications with permission | Add explicit timer/notification workflow; cannot infer ongoing execution |
| Translation | Downloaded language pairs, supported on-device translation | Candidate, no integration |
| Location/motion | GPS may work offline; Core Motion, compass, activity with permission; cached maps are distinct from network geocoding | Not integrated; no precise location collected by default |
| System access | App Intents, App Shortcuts, widgets; permitted native lifecycle windows | Existing intents/shortcuts; foreground task and restart semantics only, background manager open |
| Other apps | Share sheet and explicitly exposed actions | No arbitrary app sandbox reads or global settings control |
| Network services | Web, ChatGPT, live traffic, cloud-only files, sync, remote push | Not required for local core; cannot promise offline |

Apple references:
- Vision OCR: https://developer.apple.com/documentation/vision/recognizing-text-in-images
- Speech offline requirement: https://developer.apple.com/documentation/speech/sfspeechrecognitionrequest/requiresondevicerecognition
- Offline maps: https://support.apple.com/en-ie/105084
- Downloaded languages: https://support.apple.com/en-euro/guide/iphone/iphddb6e7264/ios
- App Intents: https://developer.apple.com/documentation/appintents
- Background processing: https://developer.apple.com/documentation/backgroundtasks/performing-long-running-tasks-on-ios-and-ipados/

## First offline knowledge-search slice

The search reads at most 64 existing app-owned notes (8 KiB each) using the existing workspace store, rejects invalid/duplicate names and unsafe or missing reads, and returns only matching note names and line counts. A literal case-insensitive substring is not semantic retrieval. An unreadable note fails the whole search, not a misleading partial result. The UI does not pass notes to a model or export results. The production adapter scans at most 128 immediate directory entries and at most 64 notes; it never recurses. Directory enumeration errors fail the search. Tests with actual synthetic files cover restart/reopen, unchanged bytes, symlink/oversize rejection, both limits and non-recursion. This is not a cross-process snapshot, persistent index, arbitrary filesystem search or automated memory. Open the source note separately to verify.

Physical acceptance: create two synthetic notes through preview/confirmation; enable airplane mode and disable Wi-Fi; search a known literal, a missing string, a case variant and a metacharacter; verify results and manually open source. Verify that changing a search query or saving clears results. Repeat after process restart. No ChatGPT or Apple Intelligence needed. Do not equate simulator, fixture or syntax parse with device success.

Next: explicit local PDF/file ingestion and task-bound source references; then qualified local model planning, lifecycle and notification work. Each new access path needs separate permission, limits and tests. No network dependency for the native core.
