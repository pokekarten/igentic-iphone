# iGentic final physical acceptance — 2026-11-30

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
