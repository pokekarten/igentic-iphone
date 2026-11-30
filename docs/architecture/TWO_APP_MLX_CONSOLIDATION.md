# Two-app consolidation — staged, no device changes

## Goal and sequencing

Keep the installed primary iGentic identity and Model Lab. Fold the bounded
MLX Preview runtime into an opt-in primary build. Retire the separate preview
only after the owner has verified data preservation and a working replacement;
reserve the released slot for a temporary physical UI/App Intents runner.
This consolidation is now prepared together with PR #436 so the primary MLX
candidate can be compiled in CI before one coordinated device session. It does
not admit arbitrary research models. The earlier baseline candidate was signed
successfully according to the physical acceptance report; the combined binary
still needs its own signing check. No third-party account or App Group required.

## Phase 1 — private inventory and backup (Mac/device boundary)

- Use the existing authorized device and Xcode/CoreDevice read-only inventory.
  Record actual app identities, signing compatibility and data categories
  privately; do not publish identifiers, user files, or model weights.
- Preserve the main app's settings, policy, task/replay journals and Keychain
  state in place. Do not copy private approval/session state between apps.
  Preserve Model Lab's model snapshots, partial downloads and measurements.
  Inventory the preview's models and unique measurements separately; do not
  assume the preview is empty or that the research lab holds a second copy.
- With owner approval, export selected model and measurement directories to
  private local storage using supported Xcode/device/file export facilities.
  Do not assume a generic app backup includes everything: model root is
  excluded from normal backup and Keychain/device-protected state may not
  be exported. If export access is blocked, stop; no deletion workaround.
- Check temporary free space. Agree a proportionate, verified recovery plan
  for irreplaceable data with the owner; downloadable pinned weights may be
  recoverable from their verified source. Do not copy all models by default.
  The existing install consent is conditional on verified backup; only the
  owner can revise it. Verify any selected copies while quiescent. Example
  (paths supplied privately on the Mac):

  ```sh
  python3 scripts/verify_local_migration_copy.py "$SOURCE_EXPORT" "$LOCAL_COPY"
  ```

  This read-only helper compares relative directory layout and regular-file
  bytes by SHA-256, with bounded traversal. It rejects missing/extra files,
  symlinks, hardlinks, special files, overlapping roots and empty inventories.
  It reports counts/status only, not filenames, hashes or contents. Run on
  separate, stable owner-controlled roots, with no concurrent writer. It
  does not verify permissions, extended attributes, backup completeness,
  authenticity, recoverability on iOS, model qualification or deletion safety.
  A matching copy of an incomplete export is still incomplete. Document
  selected source coverage privately and perform an independent restore/read
  test. Never publish backup contents or the private path list.

## Phase 2 — build primary MLX variant (first code slice)

The existing preview generator remains the default; `--primary` produces an
isolated candidate project with the same base app identity/plist and the
MLXProbe package dependency. The primary runtime flag activates only the
existing bounded installed-Qwen diagnostic and decision probe; it does not
suppress the main AppShortcutsProvider or remove the handoff URL scheme.
This does not turn the lab's research probes into production tools.

```sh
python3 scripts/prepare_native_mlx_preview.py --primary
xcodebuild -project app/iGenticDiagnostics/iGenticDiagnosticsMLXPrimary.xcodeproj \
  -scheme iGenticDiagnostics -configuration Debug -sdk iphoneos \
  -destination 'generic/platform=iOS' -jobs 1 \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build
```

The generated project intentionally retains the repository's non-production
bundle-ID placeholder. It does NOT detect the installed app, sign, install,
register a new bundle ID, or change account settings. Do not install that
placeholder. On the authorized Mac, resolve effective build settings for the
main target and its distinct test runner; compare the installed app's exact
bundle identifier, application identifier, team, Keychain access groups,
required entitlements and existing provisioning eligibility. Provide the
owner-specific signing values privately, not in Git. Confirm compatible
signing and that the main app has no preview compilation flag. Obtain explicit
approval for an in-place update only after the signed artifact is verified.
Never force an installation, delete an app, use another team, or claim that
same bundle ID alone proves data preservation. Build/run the base fallback
and generated primary target in Xcode. Simulator tests and unsigned compile
are separate from signed physical acceptance.

## Phase 3 — import only reviewed models, keep research separate

- Main app's existing LocalModelArtifactStore imports exactly the reviewed
  Qwen3 0.6B 4-bit snapshot, nine pinned files / 351383618 bytes, with the
  existing capacity check (418492482 bytes), stage/verify/rename and exclusive
  runtime lease. Use the owner-selected resident folder in Files. If a valid
  copy is already installed in the main app, reverify and reuse it; never
  overwrite automatically. An exported backup is not a trusted model pin.
- Preserve all other snapshots, partial chunks and measurements in Model Lab
  or verified local archives. Do not use the single-model production importer
  for other models. A multi-model registry/importer must be a separate bounded
  change with model-specific pin/license checks, resource limits, validation
  and tests; no automatic production promotion or arbitrary model execution.
- Keep runtime adapters replaceable. Apple Foundation / deterministic paths
  remain available independently of MLX. Do not add a shared cross-app
  container or shared credentials as a shortcut around signing/sandboxing.
- Test two fresh owner-started bounded Qwen runs, exact independent journal,
  absence of side effects, rehash after restart, cancellation, busy lease,
  resource admission and offline resident-file inference. No automatic replay
  after unknown outcome. Recheck the primary handoff and system App Intents.

## Phase 4 — prove migration and release the preview slot

The owner must explicitly approve any removal, separately from build/update
approval. Do not retire Preview if any unique data is missing, unverified or
unrecoverable, the main app does not load the admitted model, or signing is
still unresolved. Keep the primary and lab identities unchanged. Only after
successful data restoration/readback and functional acceptance should the
owner consider removal of Preview. Confirm the slot is actually available;
no assumption that offloading releases the development-app slot. Test-runner
installation, same-team compatibility and device test execution need their
own proof. Do not remove any other app or use a fourth slot.

## Delivery boundary

The generator and copy verification are offline-testable; actual data export,
restore, Apple signing, Apple native compile and physical inference require
the Mac/device. Use the existing PR for this coordinated acceptance candidate; do not merge
it to main before the applicable owner/security/physical acceptance decisions.
No new product functionality is claimed from a generated project alone.

## Shared pinned-model export catalog (second code slice)

`LocalModelMigrationCatalog` references the existing eleven immutable
`PinnedMLXSnapshot` manifests, including the two distinct 4B Qwen exports.
It exposes expected file count, total bytes, exact model ID/revision and a
conservative migration scope. Only Qwen3 0.6B is marked as the existing bounded
diagnostic; the remaining ten are research-only. The catalog does not assert
that any of them is resident, licensed for deployment, qualified for tasks,
or available for automatic routing. No runtime or import permission changes.

On the authorized Mac, in a private terminal:

```sh
swift run --package-path ios iGenticModelMigrationCheck catalog
swift run --package-path ios iGenticModelMigrationCheck verify qwen3-0.6b "$MODEL_EXPORT"
```

Choose the exact catalog key for each complete exported model directory. The
verification reads the selected stable export, uses the existing compiled
size/SHA-256 pin, and reports only public pin metadata and a fixed status.
Exit 0 means matching bytes, 2 invalid command, 3 rejected (including missing
CryptoKit), 4 output failure. No private directory path or per-file digest is
printed. The command does not download, copy, delete or run models. It is not
a backup-completeness or recoverability proof; keep the directory quiescent.
For partial downloads and unpinned measurements retain the original inventory
and independently verified copy instead. Do not treat unknown or incomplete
exports as admitted model artifacts. A successful export verification never
authorizes removing Preview or replacing the main app.

The V3 storage implementation below supersedes the earlier single-model
import limitation. Model-specific runtime qualification remains separate.
Apple host/device verification is still required: on Linux without CryptoKit
the existing verifier deliberately rejects all exports.


## Multi-model local import (third code slice)

The existing `LocalModelArtifactStore` now accepts any of the eleven compiled
catalog pins through `importPinnedModel` and rehashes the corresponding stored
artifact through `verifyInstalledModel`. No arbitrary manifest, URL download,
replacement, provider selection, shared container or cross-app authorization
is introduced. The legacy Qwen directory and Qwen-specific APIs stay intact.
Research paths are explicitly prefixed `research-` and keyed by exact catalog
revision. Both 4B Qwen variants have distinct paths; only the existing Qwen3
0.6B inference lease can expose a runtime directory. A research import is
local archival storage, not a license grant, execution qualification or
permission to distribute weights. Retain the original exports.

Each import holds the existing shared exclusive lease, checks capacity again,
copies only the compiled pin's expected regular files into a private staging
folder, verifies SHA-256 against the selected pin, checks receipt identity and
publishes only on success. Existing destinations are refused, not replaced.
No automatic cleanup of previously published artifacts. As before, assume an
owner-controlled quiescent source and private root with cooperating writers;
this is not defense against an unrelated hostile process or power-loss proof.
Extra files outside the compiled pin are not imported, so this is not a full
backup of arbitrary lab content. Keep measurements and partial chunks in the
original lab or verified private archives. Do not duplicate every snapshot
unless necessary; inventory and capacity checks come first.

The Model Center exposes an explicit catalog picker, expected model size,
per-model capacity check, Files folder import and re-verification. It captures
the selected pin when opening the file picker. Research selection is labeled
archive-only; the existing Qwen3 0.6B diagnostic remains independent of that
selection. No runtime routing changes and no automatic execution.

V3 validation on Linux: 787/787 Swift tests (five added storage tests), 14/14
existing Python generator and copy tests, structure and iOS baseline PASS.
New fixtures cover unique revision-bound paths, backward-compatible Qwen path,
coexisting research snapshots, duplicate import refusal, mismatched model or
revision receipt, cancellation, oversized fixture manifest rejection, shared
lease, and research not satisfying the Qwen runtime lookup. An initial fixture
URL equality assertion failed because of a directory trailing slash; corrected
to compare file paths and the full suite passed. Synthetic fixtures exercise
publication and rejection logic; they do not establish native CryptoKit digest
success for real model weights. SwiftUI source parsed for arm64 iOS; native
SDK type checking, unsigned MLX build, signed install, Files picker behavior,
actual migration and physical inference remain untested. No GitHub refs or
apps changed during that historical V3 run.

Next Mac slice: compile both base and primary-MLX variants, verify the existing
signing identity and available private exports, and test Qwen import/reuse plus
one explicitly selected research archive without executing it. Confirm the
original lab/preview data remains intact and independently verify transferred
bytes and actual app behavior before even considering retiring Preview.

## Consolidated installed-model inventory (fourth code slice)

The Model Center now offers one explicit check of all eleven known pinned
model destinations. This is not an inventory of other apps or arbitrary files.
The store holds its existing cooperative exclusive lease for the complete scan
and reuses the exact pinned verifier. The operation may create the private
store/lock infrastructure but does not copy, replace or delete model artifacts.
There is no automatic scan on launch. A full populated scan may read nearly
10 GB; run it only when requested, not alongside inference or import.

Each entry contains a compiled catalog descriptor and one of `missing`,
`verifiedBytes`, `rejected`, `verificationUnavailable`. Missing and unsafe
filesystem entries are distinguished without following links; verification
unavailable is not a successful check. A receipt must match the pin's model,
revision, file count and byte total. Cancellation or an unsafe store/lease
failure aborts the entire scan instead of returning a partial success.
No device paths, per-file hashes or private text are emitted. The UI displays
only the point-in-time results and discards them on import, cancellation or
loss of the active scene. A research entry remains research-only even after
successful byte verification. No runtime admission or deletion authorization
is derived from the inventory. Keep original backups and independently verify
actual inference and owner-visible functionality before retiring Preview.

The Mac must still compile the primary MLX variant with Xcode, verify real
CryptoKit digest behavior, test the Files picker and inventory UI, and resolve
signing. The inventory is only the primary app's own known-model store; lab
measurements, unknown model revisions and partial transfers require separate
private inventory/backup checks. No App Group or shared cross-app container
is introduced.

V4 validation: full Linux Swift suite 791/791 PASS (four additional inventory
regression tests), existing Python generator/copy suites 14/14 PASS,
repository structure and iOS baseline PASS, arm64 iOS SwiftUI source syntax
parse PASS. The real digest verifier remains unavailable on this Linux host;
fixture receipts are not real model verification. Cumulative patch checked
against clean product tree `3ab6432498d0902c620c7048c805e65ffb874d8c`.
No device access, install, migration, deletion, or GitHub ref change.

## Native build gate for both variants (fifth code slice)

The existing native MLX workflow is extended with an
independent `preview` / `primary` matrix (fail-fast disabled). Both jobs use
an exact PR merge checkout, Xcode 27, their own generated project and derived
data, and the generic arm64 iPhoneOS destination with signing disabled. They
run the generator and metadata fixture tests before building. This is a
future CI gate, not evidence that the combined app already compiles on Apple.
No device is contacted, no app is installed, and no account or model weights
are required. The dependency resolver may still require network/cache access.

The built Info.plist check requires the correct placeholder bundle identity,
app display name, executable/package metadata, exact primary handoff URL
registration (and no URL registration on Preview), and unchanged permission
usage descriptions. The workflow independently checks arm64 and confirms the
base project and plist were not modified. These checks do not prove entitlements,
provisioning, signed binary identity, App Intents system execution or data
preservation. The actual owner bundle/team remains local; CI placeholders are
not for installing on the owner's phone.

For Mac/Codex: fetch the exact current candidate from PR #436 into an isolated
clean checkout. No ZIP or patch is needed. The standalone V5 reference is
`46f31633f9331c961c5981910ca5f7fb30b6868c`; the combined PR preserves the
historical acceptance report. Generate `--primary` and use the unsigned build
and metadata commands from the matrix job if a native CI result is unavailable
or a specific failure needs diagnosis. Do not select a physical destination
for compilation. Reuse the authorized existing signing identity privately;
verify the combined signed artifact and the agreed recovery plan before an
owner-approved in-place update. Manual USB acceptance does not need a fourth
app slot or a wireless tunnel. Exercise local agent functionality first, then
Siri/Shortcuts and the separate ChatGPT return path. Use only a specifically
approved synthetic reminder write after the applicable safety gates, with
independent readback; never retry an uncertain save. Retire Preview only if
its unique data is recoverable, the replacement works and the owner approves.
Keep Model Lab until its independent research needs are addressed.

Migration priority is Qwen3 0.6B only if missing from the primary model store
and needed for the bounded diagnostic. The ten research pins do not need to
be duplicated into the main app merely to retire Preview: retain them in
Model Lab or independently verified private archives. Do not assume copies
exist; inventory all unique data before any retirement decision. The model
store capacity check remains per import and must be repeated at publication
attempt, not treated as a storage reservation. A verified backup alone is
not a deletion authorization. Signing and a tested replacement remain required.

V5 offline validation: seven new built-metadata fixture tests (including wrong
identity, missing or modified handoff, Preview registration, permission drift,
invalid executable, invalid plist shape), six generator tests and eight copy
verification tests PASS; structure, iOS baseline and actionlint PASS. The
existing full 791-test Swift result belongs to V4; no Swift sources changed
in V5 and no new full Swift run is claimed. Native Apple build of the new
matrix was NOT_TESTED at the time of that standalone V5 validation. Current
combined-PR CI and device results must be checked separately.
