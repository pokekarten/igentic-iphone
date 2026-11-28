# Codex Next Task

Repository: `pokekarten/igentic-iphone`

## Status

Codex may be used for bounded, source-backed implementation or validation work when live GitHub shows that no active implementation PR conflicts with the task.

Codex is not a source of truth for current issue, branch, pull-request or check state. Every run must reconcile live GitHub first and must not revive a target from this file merely because the text is older than the repository.

## Physical acceptance handoff — 2026-11-28

Do not start a parallel implementation PR. PR #436 is the consolidated
integration track; PR #433 is its remaining child until live GitHub proves
otherwise. The owner has requested completion of the GitHub/Linux work before
Codex uses the Mac or iPhone. This section is a runbook, not permission to
ignore outstanding CI, repository rules or device consent.

### Gate 0 — validate the handoff

- Reconcile PR #436, #433 and issue #418 against live GitHub. Require the
  remaining child to be consolidated, current-head CI and security checks to
  pass, and the owner to identify the exact authorized test SHA. Do not equate
  the older main baseline with the consolidated candidate.
- Fetch that SHA, record it, and use a clean separate worktree. Never reset
  unrelated local work, force-push, or merge to main as part of a device test.
- Read [the current device checklist](device-test-checklist.md) and
  [read-only readiness](PHYSICAL_IPHONE_READINESS.md). Review live issues #286
  and #287 separately; device evidence cannot resolve repository enforcement.
- Confirm the owner permits the particular device and test path. Stop if the
  Mac is unavailable, the target cannot be uniquely identified, or required
  trust, Developer Mode, signing or consent is missing.

### Gate 1 — read-only host and device preflight

Run from the selected clean checkout:

```bash
git rev-parse HEAD
git status --short
xcodebuild -version
python3 scripts/validate_repo_structure.py
python3 scripts/validate_ios27_baseline.py
python3 scripts/validation_summary.py
python3 -m unittest discover -s scripts -p 'test_iphone_*_readiness.py'
python3 scripts/check-physical-iphone-readiness.py --json
```

For the authorized transport, use
`python3 scripts/iphone_wireless_readiness.py --require-wireless-candidate`
or `python3 scripts/iphone_usb_readiness.py --require-usb-candidate`.
Treat discovery as reachability only. Verify target identity privately; do not
record device identifiers or use arbitrary first-device selection. Do not
install tooling or change Mac/iPhone settings to manufacture a passing result.
Run the current-tree acceptance runner separately if local host validation is
needed: `bash scripts/test-integrated-iphone-acceptance.sh`. Its default path
does not run inference.

### Gate 2 — signed app and native Shortcuts

Use `app/iGenticDiagnostics/iGenticDiagnostics.xcodeproj`, scheme
`iGenticDiagnostics`, with the authorized physical iPhone and locally selected
development team. Follow the checklist for signing, build, install, launch and
relaunch. Do not commit credentials, profiles, team/device IDs or local build
products. No unattended bypass of Apple dialogs.

Use the actual signed app's `Metadata.appintents/extract.actionsdata` with
`scripts/shortcuts/status_loop_factory.py --metadata` for both
`--kind status-loop` and `--kind agent-result`. Follow the
[Shortcut factory and setup manager](../scripts/shortcuts/README.md)
for private candidate generation, review, signing and owner-controlled import.
Check actual iCloud synchronization and iPhone import independently. Run the
status loop twice with distinct synthetic tasks; observe the visible result and
independent correlated local receipt for each. Test the diagnostic result
Shortcut separately. Unknown execution is not permission to retry.

### Gate 3 — remaining physical-only paths

Execute the individual scenarios in the device checklist in order:
standalone local agent, Siri invocation, explicitly approved ChatGPT Shortcut
exchange, authenticated private Site/MCP handoff, audio interruptions/offline
dictation, and local protected storage. Keep all synthetic results review-only;
no actual personal data, unapproved writes or automatic external delegation.
Stop an uncertain side effect instead of repeating it.

Model work is separately opted in. Follow
[Physical model benchmark V1](model-research/PHYSICAL_MODEL_BENCHMARK_V1.md)
and only admitted installed artifacts; distinguish existing implemented V0/lab
measurements from proposed V1 work. Record actual thermal state, footprint and
latency, never invented measurements. FunctionGemma #326 requires legitimate
upstream access. Mac Ollama worker #350 is a separate direct-local-model test:
no Codex inference fallback, no download, no automatic model-generated commands.

### Gate 4 — evidence and closeout

Complete [the device report template](reports/iphone-air-validation-template.md)
with exact SHA, environment, per-path OBSERVED/AUTOMATED/ASSUMED/NOT_AVAILABLE/
FAILED states, sanitized evidence references and precise blockers. Keep
signing details, raw task IDs, personal text, model output and device captures
private. Only report an observed physical pass for a path actually executed.
Update issue #418 with sanitized outcomes; no new implementation PR unless a
specific reproducible defect requires one and existing work has been reconciled.
Do not declare the full loop complete from simulator, fixtures, an unsigned
build, or a receipt alone.

## Current use boundary

The early-kernel tasks previously listed here (thread-safe audit logging, approval-state guard, and initial tool/memory stubs) are completed foundation and are not the next task.

Current work should instead be selected from live, source-backed issues and kept narrow. Suitable task classes include:

1. deterministic repository/security admission work with explicit trust-boundary tests;
2. bounded state/documentation reconciliation when live code and operating documents diverge;
3. host-only model evidence execution using already-frozen benchmark/runner contracts;
4. small product slices that preserve deterministic policy/approval authority and have exact tests.

## Required preflight

Before changing product files, Codex must:

1. read current `main`;
2. check for an existing open implementation PR;
3. read the exact selected issue and its comments;
4. inspect equivalent branches/PRs to avoid duplicate work;
5. record the exact starting SHA;
6. stay inside the issue scope, acceptance criteria and stop rules.

If live GitHub conflicts with this document, live GitHub wins.

## Research execution boundary

Host evidence tasks must preserve their precommitted benchmark/model contracts. Do not repair weak model outputs, select favorable seeds/cases, change decoding after seeing results, or promote host evidence to physical-iPhone evidence.

Apple Foundation Models host execution requires an eligible Apple-Silicon Mac. Qwen host execution does not inherently require a Mac. Gated model work such as FunctionGemma must satisfy the exact upstream license/provenance gate before adapter or training work.

## Validation

Always run the validation required by the selected issue. Baseline repository validation is:

```bash
python3 scripts/validate_repo_structure.py
```

Swift source changes normally also require:

```bash
cd ios && swift test
```

Do not report completion unless the evidence matches the exact branch/head being reported.

## Stop rules

Codex must stop or return the exact blocker if a task would require work outside its issue contract, including:

- a second conflicting implementation PR;
- model weights or gated artifacts without legitimate access;
- secrets, signing credentials or real personal data;
- benchmark/test target leakage or post-result repair;
- physical-device readiness claims without physical-device evidence;
- broad external-provider, persistence, memory-content or side-effect expansion not explicitly authorized by the selected issue.

Keep models advisory. Deterministic policy, approval, schema validation, execution boundaries and audit remain authoritative.
