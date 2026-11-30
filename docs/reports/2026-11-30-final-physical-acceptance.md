# iGentic final physical acceptance — 2026-11-30

## Current status — 2026-12-01

**SIGNED COMBINED BUILD PREPARED; PHYSICAL ACCEPTANCE NOT TESTED.**
This dated update supersedes the earlier missing-V5, unsigned-combined-build
and cancelled-CodeQL blockers. The 30 November report below remains historical.

### Evidence and identity

- Live GitHub readback before this documentation-only update: PR #436 was
  Draft/open and mergeable, product head `bb810a133d383c5f9156f82e64301e871eec9855`,
  tree `5e39e4f6b0703693d21dc2d58551841b0ab08943`, main `0ec6d2028711572b3da828194471a788790b61d8`.
  V5 is included (second parent `46f31633f9331c961c5981910ca5f7fb30b6868c`).
  All 20 check runs succeeded on that head, including
  [both unsigned native MLX builds](https://github.com/pokekarten/igentic-iphone/actions/runs/46525422067),
  Swift Linux/macOS, base-app simulator and CodeQL.
  This is evidence for the named product head, not an assertion that checks
  for a later documentation commit have completed.
- The owner-supplied 1 December local Mac result reports a successfully built
  and signed ARM64 MLX Primary executable from that exact product source,
  existing primary bundle identity, build 2, local signature/profile checks
  passed; executable SHA-256:
  `ae10b9f4849d6b4d80126447d329d5420c78212f15e59f4797e2c4c9a533301f`.
  The repository reviewer has not independently accessed the signed artifact
  or raw local logs. This is a reported local build result, not a device result.
- Reported USB/CoreDevice connection and Developer Mode active. iGentic,
  Model Lab and MLX Preview remain installed at build 1. Build 2 has not
  been installed or launched; no export, backup, deletion or system write.

| Check | Status | Evidence / next action |
| --- | --- | --- |
| Exact product source, V5 and CI | PASS | Live GitHub, 20/20 for named head |
| Combined signed build 2 | PASS | Owner-supplied local build/signature/profile result only |
| USB readiness | PASS | Reported local discovery only |
| Verified backup / recovery | BLOCKED | No verified backup; only metadata inventory authorized; no approved export or alternative recovery route |
| Install and actual foreground launch of build 2 | NOT_TESTED | Install is blocked by the unsatisfied owner condition; no attempt |
| Local agent, Foundation Models, Qwen inference and migration | NOT_TESTED | No new device execution |
| App Shortcuts metadata on signed build 2 | NOT_TESTED | Local warning needs target-specific artifact inspection |
| App Intents, Siri, Shortcuts, ChatGPT extension and actual authenticated return | NOT_TESTED | Separate physical checks |
| Reminder draft/cancel and real write/readback | NOT_TESTED | Real write also needs applicable existing security gates and specific owner approval |
| Preview retirement | NOT_TESTED | Retain both other apps until replacement and recoverability established |
| Swift CodeQL execution | PASS | Current product head; coverage limitations below |
| Main enforcement / independent review / merge | BLOCKED | #286, #287, review and owner decision open |

### App Shortcuts: investigate the artifact, not the whole build

The provider `iGenticDiagnosticsShortcuts` is guarded by
`#if !IGENTIC_LOCAL_MLX_PREVIEW` in the app wrapper. The generator sets
`IGENTIC_LOCAL_MLX_PRIMARY` for primary, not the preview flag.
The exact-head hosted primary build (Xcode 27.1,
[job](https://github.com/pokekarten/igentic-iphone/actions/runs/46525422067/job/142225030830))
wrote `Metadata.appintents` and copied AppIntents SSU YAML; the preview
[job](https://github.com/pokekarten/igentic-iphone/actions/runs/46525422067/job/142225030153)
wrote metadata but explicitly skipped training with “No AppShortcuts found”.
The base simulator UI runner also skipped that training. Thus the reported
local message is expected for preview/runner but an unexplained difference
if emitted by the actual primary app target. Do not equate typed App Intents
with featured App Shortcuts or system registration. On the Mac, inspect the
existing signed build's exact target/project, effective primary/preview flags,
`Metadata.appintents/extract.actionsdata` and SSU metadata privately. Use
`python3 scripts/shortcuts/status_loop_factory.py --metadata <metadata-file>`
for the typed status-loop contract only; it does not prove featured shortcuts.
If the primary provider is missing, isolate the extraction/configuration
defect and correct it before claiming Siri/Shortcuts PASS. No blanket rebuild
or shortcut import based on the warning alone.

### Proportionate recovery decision (owner action, no device changes here)

The owner's in-place-install consent remains conditional on verified backup;
metadata-only consent does not authorize exporting app contents. A compatible
identity normally preserves the sandbox, but is not a recovery guarantee.
Agree one private, targeted recovery plan:

- Primary settings, local task/replay journals and unique preferences:
  authorize a supported private backup/export with sufficient storage and
  verify independent readable recovery of the selected categories; preserve
  Keychain/session state in place, never transplant it across apps.
- Pinned model weights: separate verified, replaceable exact revisions from
  unique/partial files. The [Model Center documentation](../architecture/NATIVE_MODEL_CENTER_V1.md)
  explicitly excludes the model root from ordinary backup. A cloud-only
  folder is not an offline copy. Reuse an independently verified resident
  copy or verify a re-download/reimport path for needed pins; do not claim
  recovery from a catalog entry or URL alone. Prioritize Qwen3 0.6B.
- Measurements, research results and unique downloads: keep Model Lab and
  Preview untouched initially. Before later retirement, separately authorize
  and verify recoverable copies of unique data, or explicitly decide that
  specific data are disposable. No blanket duplication of all eleven pins.

Use the existing read-only `scripts/verify_local_migration_copy.py` on
authorized stable exports/independent copies and the pinned model verifier
for actual weights. Equality is not proof of export completeness or iOS
restore. Verify scope and a meaningful restore/read test where supported;
otherwise disclose the residual limitation and obtain an explicit revised
owner decision. Two external copies/drives are not an automatic new gate;
a proportional private recovery route may suffice if verified and approved.
No export or restore attempted here.

### Security and integration

- The historical cancelled Swift job was on report head `55e4a8a`
  ([job](https://github.com/pokekarten/igentic-iphone/actions/runs/46499036258/job/142131656374));
  the earlier product head `3b8b1a5` actually has successful Swift CodeQL.
  Old cancelled-job logs are unavailable (404), and step details empty:
  exact cause cannot be established. Do not infer a product defect or restart
  that old run. Subsequent `78a64f6` and combined `bb810a1` succeeded.
  Current [Swift log](https://github.com/pokekarten/igentic-iphone/actions/runs/46525410485/job/142224998801)
  confirms SARIF upload, with two failed autobuild attempts (Xcode 26.6 /
  missing resource bundle; implicit MLXProbe macOS 10.13 vs dependencies
  requiring 13/14). PR diff truncated at 300 files, per-file coverage not
  enabled; no complete-coverage/zero-alert claim. Alert API is inaccessible
  through this integration. Independent reviewer should examine findings and
  coverage; existing manual Xcode 27 workflow is available for targeted
  review if needed.
- Live main protected=false, rulesets=[]; detailed protection API denied
  (403). Seven COMMENTED reviews, no APPROVED independent review.
  #286 requires owner-admin activation and verification of default-branch
  PR/required exact trusted `commit-email-privacy` enforcement, restricted
  bypass, force-push and deletion; base workflow already exists and passes.
  #287 explicitly waits for #286, a bounded trusted-base scanner change,
  real post-merge event proof, then mandatory status enforcement. No new PR
  or settings changes here.
- The one-active-PR ordering and requirement to finish #287 before #436
  release can cause a process deadlock. Ask the owner/reviewer to decide
  explicit sequencing (separate source integration from real-action/release
  enablement only if the existing admission requirements are formally
  reconciled). Do not silently relax actual security gates or merge now.
  Neither issue is a technical prerequisite to nonwriting local smoke.

**Next:** owner approves a concrete private backup/recovery scope and
destination (or explicitly revises the existing condition after risk review);
Mac verifies recovery and existing signed artifact metadata, then requests
the applicable in-place installation approval. Reuse build 2 if still
compatible and valid. Observe actual launch, local agent, then independent
model/Siri/ChatGPT checks. Preserve other apps initially. In parallel,
owner-admin can resolve #286 and arrange review/ordering of #287. No new
implementation PR, device operation, permission change or merge in this update.

---

## Historical report — 2026-11-30

## Decision

**NOT READY – REMAINING BLOCKERS.** The PR's ordinary CI and hosted simulator
tests are now green, and an identity-compatible signed iPhoneOS build has been
prepared. The build has **not** been installed on the physical phone. No full
on-device Agent Loop was exercised, Swift CodeQL was cancelled, and independent
Security review is absent. No reminder, note, or other persistent system
content was created or changed.

## Exact source and environment

- Repository: `pokekarten/igentic-iphone`
- PR: [#436](https://github.com/pokekarten/igentic-iphone/pull/436)
- Issue: [#418](https://github.com/pokekarten/igentic-iphone/issues/418)
- Product source commit: `3b8b1a5bab5ca6b2951a8a642c174a7d6fd38f47`
- Product Git tree: `3ab6432498d0902c620c7048c805e65ffb874d8c`
- Report/documentation commit at time of update: `55e4a8a91de62e2a58cf7122a578a1572f64904e`
- Working copy: isolated clean checkout; the user's older worktree and its
  pre-existing project/signing edits were left untouched and used only as the
  local source for existing identity settings.
- Mac: macOS 27.2.1, Xcode 27.2, Swift 6.4.2, Python 3.14.7,
  Node 26.10.0/npm 11.19.1, 8 GiB RAM, 26 GiB available disk at preflight.
- Physical target: paired iPhone Air, iOS 27.2.1, Developer Mode enabled,
  USB/CoreDevice tunnel available. Wi-Fi CoreDevice transport unavailable.
- Xcode was already signed in to the intended Personal Team. Automatic signing
  was explicitly authorized and produced a matching signed candidate/profile;
  Xcode may have created or refreshed signing assets under that authorization.
  No Apple account login or team selection was changed.
- No app was removed, offloaded, updated, or installed during this run.
- No app data container was exported or copied. Only app-list/container
  accessibility metadata was read; all three installed app data stores remain
  untouched.
- Read-only local backup inventory found no Finder/iOS device backup. No
  encrypted external backup drive is attached.
- No Expo/EAS credential directory, EAS CLI, or exported Expo signing package
  was present in the checked standard locations. Xcode has four local
  provisioning profiles, including one current profile matching the installed
  iGentic app identity and one registered device.

## Evidence matrix

Statuses describe only this run against the exact source above. `PASS` is
limited to the stated assertion; it does not transfer to a broader workflow.

| Test ID | Function / environment | Expected result | Actual result and verification | Status | Blocker / fix |
|---|---|---|---|---|---|
| GIT-01 | PR head and tree | Match requested SHA/tree | `git fetch` and isolated checkout matched both exact values | PASS | None |
| GIT-02 | Primary worktree safety | Preserve local changes | Primary checkout was 8 commits behind and dirty; not edited or cleaned | PASS | None |
| CI-01 | Live PR checks | Exact-head ordinary checks complete | 16 ordinary checks passed, including Mac/Linux Swift, Apple Foundation host, Xcode preflight, MLX build, plugin, and repo checks. Hosted simulator job passed. Swift CodeQL job was cancelled; aggregate CodeQL was skipped/neutral | BLOCKED | CodeQL is not a security clearance; independent review remains required |
| HOST-01 | Repository structure | Validator passes | `python3 scripts/validate_repo_structure.py` passed | PASS | None |
| HOST-02 | iOS baseline | Baseline validator passes | `python3 scripts/validate_ios27_baseline.py` passed | PASS | None |
| HOST-03 | Swift host package | Build and all unit tests pass | `swift test --package-path ios --jobs 1`: 406/406 passed; `swift build` passed | PASS | Existing compiler deprecation and test concurrency warnings remain |
| HOST-04 | Python validation | All suites pass | Runner regression 5/5; scripts 307/307; root tests 36/36; shortcut tests 21/21; autonomy tests 14/14; combined 378 distinct tests passed | PASS | None |
| PLUG-01 | iPhone-connect Node suite | Tests and UI build pass | Offline `npm ci`; `npm test`: 253 passed, 0 failed, 1 optional Swift-policy-helper test skipped; `npm run build:ui` passed | PASS | Optional helper test was skipped because helper was not configured in this invocation |
| DEVICE-01 | Read-only readiness | Physical iPhone candidate found | `physical_device_count=1`, `usb-coredevice`, `physical_test_ready=true` | PASS | Readiness only permits an attempt |
| DEVICE-02 | USB/Wi-Fi discovery | Report actual routes | USB paired/registered/tunnel present; Wi-Fi candidate false and no wireless tunnel | PASS | Wi-Fi physical test cannot run without route |
| MCP-01 | Plugin doctor | Configured physical backend | Reports configured physical iPhone and USB CoreDevice route | PASS | Does not prove display control |
| MCP-02 | Plugin fixed-route smoke | Fresh own-app action and receipt | Physical backend, 16 tools; Discovery action and receipt verified; no private content returned | PASS | Limited to allowlisted diagnostics/discovery route |
| MCP-03 | USB transport smoke | Independent process verification | Installed=true, process observed and independently checked; foreground and view navigation explicitly false | PASS | Process evidence only |
| MCP-04 | Wi-Fi transport smoke | Active wireless route | Returned `requestedPhysicalTransportNotVerified` | BLOCKED | No active wireless tunnel; no cable or network setting changed |
| APP-01 | Installed app identity | Candidate artifact correlated to installed app | Installed apps are iGentic build 1, Model Lab build 1, MLX Preview build 1. Clean candidate project defaults to `org.example.iGenticDiagnostics`; signed candidate used the existing local iGentic bundle/team settings, and bundle identity matched. Candidate source/build identity is not established on device | BLOCKED | Owner conditionally approved in-place installation, but only after data backup is verified; none is available |
| APP-02 | Unsigned native iPhoneOS build | Candidate compiles for device SDK | `xcodebuild ... -sdk iphoneos ... CODE_SIGNING_ALLOWED=NO build` succeeded; executable SHA-256 `2f1224b2a239e736b0c9d065ea6db04bf74ce854e6867cb73151d39f8e78f2de` | PASS | Unsigned artifact was not installed; hash is not a signed device-build identity |
| APP-04 | Signed same-identity candidate preparation | Exact source builds with matching app identity and valid development signing | Source `55e4a8a91de62e2a58cf7122a578a1572f64904e` (tree `286f871d41575a925829971ce1abe860696599a2`); its product code is unchanged from `3b8b1a5`. Xcode automatic signing built an arm64 iPhoneOS app; strict codesign verification passed; embedded and Xcode-local matching profiles were unexpired and matched the signed team and app bundle identity. Signed executable SHA-256: `a4f554d3049b48538ede207b196fbeb010bfda49527bf32a97e4904c707deb5a` | PASS | Artifact is prepared locally only; it has not been installed |
| APP-05 | Signed candidate installed on phone | Installed build correlates to signed candidate | Not installed; no device data was changed | NOT_TESTED | Requires separate owner approval after the requested data backup/recovery review |
| APP-03 | Candidate physical app UI | Exercise screens, restart, foreground/background, offline | No candidate build installed and no general device UI control session was available | NOT_TESTED | Computer Use iPhone Mirroring is unavailable in this run; current diagnostics bridge only supports fixed own-app routes |
| SIM-01 | Integrated isolated local simulator suite | UI/AppIntent simulator tests complete | Local integrated run ended with CoreSimulator `NSMachErrorDomain Code=-308` (“server died”); no app assertion failure was established | BLOCKED | Local simulator service failure |
| SIM-02 | Hosted PR simulator | Exact-head simulator app/UI acceptance | GitHub check “Build and launch diagnostic app in simulator” passed on PR head `55e4a8a…` | PASS | Hosted simulator is not physical-device evidence |
| MODEL-01 | Apple Foundation Models | Actual proposal inference | Not run on the physical phone. Earlier historical Mac probe is not current device evidence | NOT_TESTED | Candidate not installed; current-run model capability was not established |
| REM-01 | Deterministic reminder draft and cancel | Draft correct; cancellation creates nothing | Not exercised on physical app in this run | NOT_TESTED | Requires candidate app UI workflow |
| REM-02 | One approved reminder write/readback | Exactly one synthetic write and independent verification | No write attempted | NOT_TESTED | Requires exact draft/target owner approval and candidate identity; no approval was requested because the draft was never presented |
| SHORT-01 | Native App Intents / Shortcuts status loop | Fresh correlated finished result, no remote action | Not invoked on physical phone in this run | NOT_TESTED | Historical status-loop evidence is not transferred to this head/build |
| SIRI-01 | Siri invocation | Real Siri-to-iGentic result | Not invoked | NOT_TESTED | Requires owner-side interaction on the physical phone |
| CHAT-01 | Apple ChatGPT Extension through Shortcuts | Synthetic response returned to correct task | Not invoked | NOT_TESTED | Distinct from local MCP tests and the ChatGPT consumer app |
| CHAT-02 | ChatGPT Site/plugin or authenticated account callback | Actual authenticated same-chat return | Not invoked; local plugin tests only establish fixture/contract behavior | NOT_TESTED | No live ChatGPT account return path verified |
| AGENT-01 | Full local Agent Loop | Request → proposal → approval → one action → independent readback | Not executed on physical phone | NOT_TESTED | Physical candidate installation/UI and owner-approved write/readback are outstanding |

## App identity, signing, and data preservation

The clean PR project leaves `DEVELOPMENT_TEAM` empty and defaults to
`org.example.iGenticDiagnostics`, while the installed primary app uses the
existing owner-configured identity. The preserved local project edits contain
the app's existing bundle/team settings. I used those settings as command-line
overrides in the isolated PR checkout; I did not edit or commit the dirty
project file. The first signing attempt used the wrong team value and is not
evidence of an absent Xcode account. The corrected build used the already
signed-in Personal Team and automatic signing, and its identity, signature,
embedded profile, expiration and ARM64 executable were verified locally.

No app was installed or updated. The signed executable hash is a build
identity, not evidence that the phone runs it. No model files, preferences,
task journals, measurements, Keychain items or app containers were exported.
CoreDevice metadata confirms three installed developer apps at bundle version
1 with accessible containers; that does not prove a backup or restore. There is
no external physical backup drive connected, and the Model Center's model root
is excluded from normal app backup. A complete preservation/migration decision
therefore remains open.

## Product and release assessment

- The fixed physical Diagnostics/Discovery MCP path works over USB with an
  app-owned fresh navigation receipt.
- The USB process-only path does not prove a foreground view.
- No evidence in this run proves that the main app works without the Mac or
  without Internet; no radio-off test was performed.
- No current-run physical local model inference was performed. An MLX build or
  a historical Mac probe is not inference evidence.
- Siri, Shortcuts execution, Apple ChatGPT Extension, Site/plugin account path,
  reminder draft/cancel/write and independent reminder readback are untested
  on the candidate build.
- The full physical Agent Loop is not accepted.
- PR #436 remains Draft/open. Independent Security review, terminal exact-head
  CodeQL analysis (Swift job cancelled), owner approval, and main-branch
  governance/release gates remain open.
- V5 archive `igentic-two-app-native-build-v5.zip` was not found in GitHub
  issue/PR bodies or comments, repository code search, Actions artifacts, or
  releases; it was also absent from searched local attachment/download/temp and
  repository locations. Its stated SHA/tree/file count/tests remain unverified.
- Issues #286 and #287 remain open. #287 is explicitly blocked on owner-side
  main branch enforcement in #286; the main branch is not ready for merge.
- No merge to `main` was performed.

## Next required steps

1. Locate or attach the V5 archive, or provide a GitHub Actions artifact/run
   containing it; verify its SHA-256 before extraction and testing.
2. The owner selected metadata-only inventory and did not authorize app
   container export. No local device backup was found. To satisfy the required
   backup condition, obtain a private external drive and renewed explicit
   authorization for two independent copies, or provide an existing verified
   restorable backup. The owner's separate in-place installation approval is
   conditional on this verification; do not install before it.
3. After the backup condition is satisfied, install only the existing iGentic
   bundle using the signed artifact, verify the app starts, and record its
   executable digest privately.
4. Run and independently verify the local Status Loop, Siri and ChatGPT paths
   separately, with fresh task correlation and no private text in GitHub.
5. Perform the reminder cancel test first. Only after showing the exact
   synthetic draft and destination, obtain one specific write approval; attempt
   once and independently read back. Never retry an uncertain save.
6. Resolve why Swift CodeQL was cancelled and repeat on the exact current head;
   retain the hosted simulator pass as simulator-only evidence.
7. Obtain an independent Security review and complete the separately tracked
   main-branch and release governance gates before owner merge review.

## Physical follow-up — 2026-12-01

This addendum supersedes the earlier *Next required steps* for the narrow
same-identity update and records a separate physical run. It does not change
the historical 2026-11-30 observations above.

### Tested candidate and device result

- Product source: `bb810a133d383c5f9156f82e64301e871eec9855`; tree
  `5e39e4f6b0703693d21dc2d58551841b0ab08943`. The PR documentation head at
  the time of this follow-up was `5dacf38ae7d83fdaeab6b2855707c7dd1582f974`.
- The already prepared signed ARM64 primary build 2 was rechecked locally.
  Strict code-signature verification passed; the embedded development profile
  was unexpired and matched the app bundle identifier and signing team. The
  executable SHA-256 was
  `ae10b9f4849d6b4d80126447d329d5420c78212f15e59f4797e2c4c9a533301f`.
- The owner explicitly authorized the ordinary same-identity in-place update
  without a comprehensive backup prerequisite. Build 2 was installed over the
  existing iGentic app and launched. CoreDevice then reported bundle version
  2 and independently observed the app process. The app was then terminated
  and relaunched once; CoreDevice again reported build 2 and observed its
  process. No app-container export,
  backup, deletion, or change to Model Lab or MLX Preview was performed.
- Physical plugin checks after installation: `npm run doctor` found the USB
  CoreDevice route; `npm run smoke` returned `backend=physical`, 16 tools,
  verified fixed Diagnostics/Discovery action and receipt, and no private
  content; `npm run smoke:usb` independently observed the iGentic process.
  The USB process-only result explicitly did not verify foreground state or
  view navigation. The `iphone_*` UI session attempt returned `backendFailed`
  and was stopped without retry. MobileCLI screen/accessibility tools were
  unavailable because their on-device agent is not installed; no extra app was
  installed to provide it. Separately, a local CoreDevice screenshot after the
  fixed smoke showed the app's visible **Explore / Local discovery** screen.
  The screenshot remained private and was not committed or uploaded.

### Current acceptance matrix

| Test | Status | Evidence / limit |
|---|---|---|
| Exact product source | PASS | `bb810a1…`; expected tree matched |
| Signed primary build 2 | PASS | ARM64; strict signature and profile identity/validity checks; executable hash above |
| In-place install | PASS | Existing iGentic bundle updated to version 2; Model Lab and Preview remain version 1 |
| App process launch | PASS | CoreDevice launch plus independent process observation |
| Own-app restart | PASS | Terminated only iGentic, relaunched same bundle, rechecked installed build 2 and observed process |
| Fixed physical Diagnostics/Discovery route | PASS | Physical MCP smoke action and fresh app-owned receipt; no private content returned |
| Visible Explore screen | PASS | Private CoreDevice screenshot showed iGentic's Explore / Local discovery view; image was not published |
| Broader visual/accessibility UI and settings retention | NOT_TESTED | No accessibility tree, remaining screens or before/after settings comparison; no app-container inspection was authorized |
| Featured App Shortcut build metadata | FAIL | Swift constant metadata contains `iGenticDiagnosticsShortcuts` and its phrases; `IGENTIC_LOCAL_MLX_PRIMARY` is active and the Preview flag is absent. However, the local signed Debug app has no `Metadata.appintents/extract.actionsdata`, and Xcode's training step reported “No AppShortcuts found - Skipping.” This is a local metadata extraction failure, not proof that physical Shortcuts discovery failed. The Debug executable is a small stub while app code is in `.debug.dylib`; that is a plausible cause, not yet proven. |
| Physical Shortcuts/Siri dispatch | NOT_TESTED | Requires actual system discovery/invocation; the fixed MCP route is not an App Intent test |
| Foundation Models, Qwen/MLX inference, ChatGPT return, reminder draft/write, full Agent Loop | NOT_TESTED | No model or system write was run; no reminder was created |
| Backup/restore | NOT_TESTED | No backup or export was performed; this is not a prerequisite to the already authorized ordinary update |

### Next focused work

1. Investigate App Intents metadata extraction on the signed Debug artifact. Do
   not infer discovery success from compiled Swift constants; compare a focused
   build configuration that places the app code in the main executable, then
   inspect generated metadata before another device update.
2. Continue non-writing local tests and model inventory. Physical Shortcuts,
   Siri, model selection/inference and visual UI checks need owner interaction
   on the iPhone where the available supported tools require it.
3. Keep MLX Preview and Model Lab installed. Do not write a reminder without
   the exact draft, destination and separate owner approval.
4. The live PR documentation head was `5dacf38…`; its Simulator and Swift
   CodeQL checks were still running when this addendum was prepared. Recheck
   their final state before reporting CI completion. No merge was performed.

## Primary build 3 follow-up — 2026-12-01

This is the current installed candidate and supersedes the build-2 App
Shortcut metadata failure above. Product app sources remain at
`bb810a133d383c5f9156f82e64301e871eec9855` with tree
`5e39e4f6b0703693d21dc2d58551841b0ab08943`.

- A focused ARM64 signed build used `ENABLE_DEBUG_DYLIB=NO` for the generated
  primary target. This keeps the app code in the main executable for Xcode's
  App Intents metadata extraction. The local build generated
  `Metadata.appintents/extract.actionsdata`, App Shortcut training YAML and
  NLU files.
  Strict code-signature verification passed; the profile was unexpired and
  matched the same app identity/team and the connected device. Build number is
  3; executable SHA-256:
  `87cfe2ed422649ec36704991d8a3c5f84744958cff1127b3babe2c5d3d7c1229`.
- The shortcut metadata factory's read-only preflight returned
  `metadataReady=true` for both `status-loop` and `agent-result`; it created,
  signed or imported no Shortcut.
- Build 3 was installed in place over build 2 with the same app identity.
  CoreDevice reported iGentic version 3; Model Lab and MLX Preview remained
  version 1. The app launched. The first immediate screenshot was black; a
  capture after three seconds showed the rendered iGentic Agent Home. After
  installation, the physical USB smoke again verified the fixed
  Diagnostics/Discovery action and fresh app-owned receipt with no private
  content.
- The generator and its focused regression test now set
  `ENABLE_DEBUG_DYLIB = NO` only for the generated primary target; all six
  `scripts/test_prepare_native_mlx_preview.py` tests passed. The base app
  project and Preview/runner settings remain unchanged.

| Test | Status | Evidence / limit |
|---|---|---|
| Build 3 signing and metadata | PASS | ARM64, strict signature/profile checks; App Intents and SSU/NLU files present |
| Shortcut metadata preflight | PASS | Read-only factory accepted both status-loop and agent-result descriptors |
| Build 3 in-place installation | PASS | Existing iGentic app is version 3; other two apps remain installed at version 1 |
| Build 3 visible UI | PASS | Stable post-start screenshot showed iGentic Agent Home |
| Build 3 physical Diagnostics/Discovery | PASS | Physical USB smoke verified the fixed action and fresh receipt |
| Physical Shortcuts discovery/dispatch and Siri | NOT_TESTED | Metadata is packaged; no supported iPhone Shortcuts UI session was available to verify system registration or invocation |
| Local model inference, ChatGPT return, reminder workflow and full Agent Loop | NOT_TESTED | No inference or system write was run |

The build-metadata failure is resolved for the installed primary candidate.
The iPhone's actual Shortcuts catalog still needs a system-level invocation
test; metadata presence alone is not that proof. No app data was exported, no
other app removed and no reminder created.
