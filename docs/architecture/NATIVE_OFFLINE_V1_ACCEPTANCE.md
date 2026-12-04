# Native Offline V1 — scope and acceptance

iGentic itself must remain usable with no Mac, Siri, ChatGPT, account or
network after installation and any required local resources have been
provisioned. Apple Intelligence is optional. This is a foreground-first
product, not an always-running iOS process.

See [offline capabilities](NATIVE_OFFLINE_CAPABILITIES.md) for the API
inventory. Scope first: use existing native capabilities together before
adding general model-based automation.

## Baseline workflows and evidence

- Local device status and deterministic diagnostics: existing app paths;
  physical diagnosis previously reported; repeat against the release SHA.
- Local document keyword task: owner-selected resident image, bounded
  Vision OCR, deterministic phrase selection, metadata journal. Native
  workflow integrated; repeat on a physical iPhone in airplane mode.
- Local notes, literal search and new document-to-note bridge: use the
  existing store and explicit preview/confirmation; no automatic write.
  The new bridge requires a completed matching attempt, only copies exact
  OCR source lines (never the diagnostic report), rechecks the checkpoint
  and rejects a stale note preview. This is a cooperative foreground UI
  safeguard, not a cross-store transaction or proof of OCR accuracy.
- Native speech recognition and synthesis: local language/voice resources
  must be available; no cloud fallback for dictation; device tests open.
- Manual reminders: EventKit permission and accessible destination;
  only an explicitly approved write. Account synchronization is separate.
- Optional local language model: report real availability, do not block
  the deterministic workflows. Separate Model Lab evidence is not
  integration evidence for a model in the product.

## Physical offline gate

Record exact commit, OS/build and sanitized status only. Start with a
locally resident synthetic image containing Ort and Beginn, and synthetic
notes. Disable WLAN and mobile data, including after enabling airplane
mode. Do not rely on a remote test controller for the offline claim.
Repeat with Apple Intelligence disabled where feasible.

1. Launch the app and read battery/OS status; run deterministic diagnosis.
2. Open native keyword task, choose the resident image and two unique
   phrases; inspect exact source lines and matching completed checkpoint.
3. Preview source lines as a new note. Before confirming, verify no note
   was written. Compare old/new for an existing note. Confirm explicitly,
   then open the workspace, search and read the actual saved source.
4. Force a missing or ambiguous phrase, cancel an active read, interrupt
   and reopen. A running record requires explicit abandon/reselection;
   no automatic repeat or partial result.
5. Restart the app and search the saved note again. Confirm the journal
   contains only metadata, no source text or diagnostic report. Check
   that old previews cannot overwrite changed notes or survive input
   changes/scene loss.
6. Test native speech and authorized reminder creation separately; mark
   unavailable resources/permissions as blocked, not successful.
7. Record each result independently as observed, automated, failed or
   not tested. No screenshot or private payload publication.

## Stages after the base

A. Stabilize the exact-head CI and device gate; resolve repository
   protection/privacy release gates. Preserve deterministic local tools.
B. Extend the explicit local workflow to selected PDFs/text files, local
   time/timers and calendar reads with bounded input and native permission.
C. Add qualified on-device model planning via the same typed policy and
   native executor. Local model distribution and memory/thermal limits
   are separate. No silent external fallback.
D. Add app shortcuts, widgets and legal background execution windows;
   durable recovery is more important than a resident process.
E. Opt-in connected adapters: Siri, ChatGPT, web and Mac workers.
   Network or account failures must not break the local core.

This document is an acceptance plan, not physical test evidence. Neither
Linux tests nor syntax parsing certify the iOS UI. The app does not send
the local source through an external service; system-managed backups and
cloud-only photo availability are distinct from app-local execution.
