# Real-Device Validation Checklist

Last updated: 2026-11-28 (consolidated iOS 27 candidate)

## Purpose

This checklist prepares a repeatable, privacy-safe real-iPhone validation run for the iGentic diagnostic shell. It does not claim that a physical-device test has happened.

The consolidated iOS 27 track contains a Swift package with `AgentCore` and `iGenticApp`, plus the installable `app/iGenticDiagnostics/iGenticDiagnostics.xcodeproj`. The actual device build still requires local Apple signing and a paired iPhone. The older `main` baseline may not contain the consolidated capabilities; record the exact tested commit and do not infer them from branch names. The latest status belongs in [Issue #418](https://github.com/pokekarten/igentic-iphone/issues/418).

## Evidence states

Use exactly one state for every check:

- `OBSERVED`: directly seen during the dated device run.
- `AUTOMATED`: proven by a named GitHub Actions or local command result for the tested commit.
- `ASSUMED`: expected but not directly verified.
- `NOT_AVAILABLE`: the required target, device, account or tool is not available.
- `FAILED`: attempted and did not work; record the exact error.

Never present `ASSUMED` or `AUTOMATED` evidence as a real-device observation.

## 1. Repository and build baseline

Record the exact commit before using Xcode:

```bash
python3 scripts/validate_repo_structure.py
cd ios && swift test
cd ios && swift build
```

Checklist:

- [ ] Tested commit SHA recorded.
- [ ] Repository structure validation result recorded.
- [ ] Swift test result recorded.
- [ ] Swift build result recorded.
- [ ] Relevant GitHub Actions run IDs or links recorded.
- [ ] No uncommitted production or signing material is used as evidence.

## 2. App-wrapper prerequisite

Before a physical-device test can start, confirm:

- [ ] An installable iOS app target exists in Xcode.
- [ ] The app target imports the `iGenticApp` package product.
- [ ] The app root presents `DiagnosticView` with the current approval policy, agent navigation and bounded app-owned handoff routes.
- [ ] Review the declared permissions and App Intents for the exact build. Only invoke the specific route under test; local persistence, speech, model proposals and optional transport paths are separate capabilities.
- [ ] Verify native `extract.actionsdata` with both `scripts/shortcuts/status_loop_factory.py --metadata` checks (kinds `status-loop` and `agent-result`).
- [ ] A unique bundle identifier is selected.
- [ ] An Apple Developer Team is selected locally in Xcode.
- [ ] Signing files, provisioning profiles and account identifiers are not committed.

If any item is missing, stop the device run and record `NOT_AVAILABLE`. Do not treat the Swift package build as proof that the app installed on an iPhone.

## 3. Device and environment record

- [ ] Device model recorded exactly as shown by the device or Xcode.
- [ ] iOS version recorded.
- [ ] Xcode version recorded.
- [ ] macOS version recorded.
- [ ] Test date and timezone recorded.
- [ ] Build configuration recorded.
- [ ] Network state recorded as enabled, disabled or not observed.
- [ ] No personal accounts, contacts, messages, calendars, health data or financial data are used in the test scenario.

## 4. Build, install and launch

Record each step separately:

- [ ] Open the installable app project or workspace in Xcode.
- [ ] Select the app scheme rather than a package-library scheme.
- [ ] Link the local `iGenticApp` package product.
- [ ] Confirm the app entry point presents `DiagnosticView`.
- [ ] Connect and unlock the physical test iPhone.
- [ ] Select the physical device as the run destination.
- [ ] Select the local Apple Developer Team under Signing & Capabilities.
- [ ] Confirm that the bundle identifier is unique and contains no private account identifier.
- [ ] Xcode resolves the local package products.
- [ ] The app target builds for the selected physical device.
- [ ] Signing succeeds.
- [ ] Installation succeeds.
- [ ] The app launches without an immediate crash.
- [ ] Relaunch produces the same initial diagnostic state.

For every failed step, capture the exact error text with secrets and identifiers removed.

## 5. Diagnostic UI

Confirm only what is visible on the physical device:

- [ ] Navigation title reads `iGentic Diagnostics`.
- [ ] Safety section is visible.
- [ ] Operating mode is visible.
- [ ] Audit status states that output is synthetic metadata only.
- [ ] Validation status is visible.
- [ ] Privacy status states `No private content`.
- [ ] Four synthetic scenario rows are present.
- [ ] Route, policy, approval and delegation values remain readable.
- [ ] No raw synthetic task sentence is visible.
- [ ] No real user content is visible.
- [ ] VoiceOver focus order is usable or any issue is recorded.
- [ ] Text remains readable at the tested Dynamic Type size or any issue is recorded.

## 6. Synthetic scenario expectations

Use the committed scenario IDs and metadata only:

| Scenario | Expected route | Expected approval | Expected delegation |
| --- | --- | --- | --- |
| `local-only-summary` | local tool | not required | blocked |
| `critical-reminder` | approval required | pending | approval required |
| `external-provider-check` | local tool | not required | approval required |
| `trusted-device-metadata` | local tool | not required | allowed metadata only |

Checklist:

- [ ] All four scenarios appear in stable order.
- [ ] Critical reminder remains approval-gated.
- [ ] External-provider delegation remains approval-gated.
- [ ] Local-only delegation remains blocked.
- [ ] Trusted-device result is metadata-only.
- [ ] No scenario triggers a real action.

## 7. Privacy and network boundary

For the initial local diagnostic smoke, no authentication, external model or new permissions are needed. Later opt-in capability checks are separate.

- [ ] No unexpected authentication or permission prompt appears during the local diagnostic smoke.
- [ ] Microphone/speech or Reminders permissions are only requested by their specific, explicitly initiated features; never grant them merely to pass this checklist.
- [ ] No external provider is configured or invoked in the local-only tests.
- [ ] No secret or API key is required.
- [ ] No real private data is entered.
- [ ] Any network observation is described honestly; absence of observed traffic is not a formal network audit.

## 8. Actual system-loop acceptance (separate from app launch)

Use the existing [Shortcut factory](../scripts/shortcuts/README.md), [ChatGPT Shortcut exchange contract](architecture/IGENTIC_SHORTCUTS_CHATGPT_NO_API_LOOP.md), and [integration evidence](INTEGRATED_IPHONE_ACCEPTANCE.md). Record each path separately on the exact signed build. Do not retry an uncertain side effect or expose raw user text, task IDs, account IDs, signing identifiers or protected files in public evidence.

- [ ] Device readiness: paired iOS iPhone and CoreDevice tunnel, Developer Mode and local signing independently verified.
- [ ] Local status-loop candidate: owner reviews/imports the signed Shortcut; two fresh synthetic runs reach a visible finished result, each correlated with its own local task ID and independent checkpoint. Record correlation as a boolean only.
- [ ] Native agent-result Shortcut: observe the displayed result separately from the durable diagnostic journal; test a restart/interruption without blindly repeating an unknown invocation.
- [ ] Apple Shortcuts → ChatGPT extension → iGentic: with explicit owner/provider consent, use a fixed synthetic prompt, observe a matching result in the review-only inbox, reject stale/wrong/duplicate IDs, and confirm no real write or automatic export occurred.
- [ ] Siri-first entry: invoke the configured named Shortcut and independently observe a fresh correlated result.
- [ ] Private ChatGPT Site/MCP handoff: independently verify authenticated task/result correlation, including wrong owner, swapped/expired/repeated receipts and no success on unknown delivery. Manual links, fixture receipts and local debug probes do not count as a real account-to-device loop.
- [ ] German offline dictation: explicitly start capture with installed local language assets and network disabled; verify permission denial, interruption, stop, 30-second limit, late callback rejection, TTS recovery and no automatic restart or export. Check [dictation contract](reports/OFFLINE_IOS_DICTATION_V0.md).
- [ ] Local note/workspace and Shortcut stores: verify protection during device lock, no save without review, and no loss of existing content on rejected replacement. Use only synthetic notes.
- [ ] If model execution is separately authorized, run the pinned candidates under the [physical benchmark protocol](model-research/PHYSICAL_MODEL_BENCHMARK_V1.md). Record actual measurements, not estimated temperatures or inferred memory use.

## 9. Qualitative performance record

Do not publish unsupported benchmark claims. Record only dated observations such as:

- launch felt immediate / delayed / failed,
- scrolling felt smooth / uneven,
- UI remained responsive / became unresponsive,
- device temperature change was not noticed / noticed qualitatively,
- memory or energy data was not measured unless an instrument was actually used.

Never infer production readiness from one device run.

## 10. Completion rule

A real-device validation result may be called complete only when:

- the exact commit and environment are recorded,
- build, install, launch and Diagnostic UI were directly observed,
- observed facts are separated from assumptions,
- evidence contains no private data or secrets,
- failures and unavailable prerequisites are preserved rather than hidden,
- the completed report uses `docs/reports/iphone-air-validation-template.md`.

Until the relevant system-loop rows are observed, describe the exact capability as `not-verified` or `partial`. A diagnostic-smoke pass never upgrades another route to a physical pass.
