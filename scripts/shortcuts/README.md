# iGentic Shortcut Factory — bounded status-loop candidate

This is the first local-only authoring slice, not an installed Shortcut. It targets the two existing iOS 27 App Intents, rather than inventing actions or modifying a user's Shortcuts database.

1. Build the current iGentic app with Xcode. Use the actual build's metadata; old DerivedData may contain only the diagnostics intent.
2. Preflight: `python3 scripts/shortcuts/status_loop_factory.py --metadata /path/to/iGentic.app/Metadata.appintents/extract.actionsdata`.
3. For an already signed development build, create a **new unsigned candidate**: `python3 scripts/shortcuts/status_loop_factory.py --app /path/to/iGentic.app --output /local/private/iGentic-status-unsigned.shortcut`. The parent directory must exist. No overwrite; the team identity is read from the local signature and never printed. Do not commit generated files.
4. Review the candidate plist and the AppIntent descriptor encoding against a real owner-exported Shortcut. The serialization is a hypothesis pending iOS import and runtime verification. Do not sign or install it merely because structural tests pass.
5. After review and explicit owner authorization, use Apple's `shortcuts sign --mode people-who-know-me --input /local/private/iGentic-status-unsigned.shortcut --output /local/private/iGentic-status.shortcut`, then use the system import UI. Do not bypass signing/consent. Verify iCloud synchronization separately, not from presence on the Mac.
6. Run on the physical iPhone once after verifying no pending status task. Verify the same task ID in the final finished result via the existing local `iphone_shortcut_result` tool and record only fixed booleans. Unknown results must not be blindly repeated.

The five actions are Start, parse JSON dictionary, extract taskId, Advance with fixed `status.read`, Advance with fixed `finish`. No model call, external observation sharing, arbitrary action or write to personal data is included. This is intentionally separate from the ChatGPT model action. The subsequent model-backed flow must send only the approved prompt, never automatically send the private local status observation.

Tests: `python3 -m unittest discover -s scripts/shortcuts -p 'test_*.py'`. Fixture success is not a physical acceptance pass. The generated unsigned plist contains a local signing-team identifier, so keep it private.

The preflight also checks the observed Xcode 27 String/Bool parameter and return types, non-optional parameters and background mode. The repository audit runs these fixture tests. Output is created exclusively with mode 0600; no existing file or symlink is overwritten.

## Setup Manager

Run the read-only status check with explicit paths to the signed app, private artifact directory and private iCloud folder:

    python3 scripts/shortcuts/setup_manager.py --app /path/to/iGentic.app --local /private/artifacts --cloud '/path/to/iCloud Drive/iGentic Setup'

Add `--prepare` to generate and Apple-sign missing local files, recording their digests; add `--publish` to stage the recorded signed artifact without replacing a conflicting file. Existing unrecorded artifacts can be inspected but are not automatically republished. The manager returns only fixed booleans and the next setup gate, not private library names or signing identifiers. The local manifest records the factory run and bytes; it is not an independent Apple signature attestation. iCloud upload is checked through Foundation metadata. A Mac library match is not proof of iPhone import; system import, owner authorization and the physical two-turn acceptance remain separate gates. The manager never invokes the Shortcut, accepts dialogs or modifies the Shortcuts database.


## Separate native diagnostic result candidate

Use `--kind agent-result` with the same metadata preflight or signed app
candidate generation command. The new, distinct candidate invokes only
`iGenticRunLocalDiagnosticAgentIntent` (discoverable, background, zero
parameters, String output) and Show Result. Attachment-valued slots use
`WFTextTokenAttachment`; the Show Result text slot uses
`WFTextTokenString` with U+FFFC, range `{0, 1}` and the exact native output UUID.
The existing five-action status-loop factory and Setup Manager are unchanged.
A separate manually authored candidate completed a physical diagnostic journal,
but visible result text was not independently confirmed. These fixtures
validate serialization, not system display. Do not retry an uncertain run,
automatically sign/import this candidate, or treat a journal as display proof.

## Optional two-step status completion display

The default five-action candidate ends with a String-valued Advance intent,
not an explicit display action. A finished journal or returned String does
not guarantee that the owner saw it. Keep the existing signed five-action
candidate and Setup Manager unchanged for the first physical import/run.
If the completion value is not visible, do not repeat an uncertain task.
First inspect its persisted state independently.

For a subsequent explicitly authorized test, generate a separately named
unsigned candidate from the signed app using `--kind status-loop-result`:

```bash
python3 scripts/shortcuts/status_loop_factory.py --kind status-loop-result \
  --app /path/to/iGentic.app --output /local/private/iGentic-status-result-unsigned.shortcut
```

This opt-in candidate preserves the original five actions and appends Show
Result bound via `WFTextTokenString` to the **final** Advance output UUID.
The two-step final result contains the correlation ID, `stage=finished`,
`localStatusRead=true`, `remoteActionExecuted=false`, `ownerApproved=false`,
and schema 1; it omits the intermediate status observation and next prompt.
The display action requests local presentation only, not another native
read or external transfer. Its plist encoding and output visibility still
need Apple signing, supported import and physical verification. The local
Setup Manager does not prepare or publish this optional variant.

## Inspect the existing iPhone library entry without running it

After a tap with no new journal ID, do not tap Play again. Open only the
known entry on the iPhone using Apple's documented navigation URL:

    shortcuts://open-shortcut?name=iGentic%20Status-Loop%20Zwei-Schritt%20Test

[Apple: open a specific shortcut](https://support.apple.com/de-de/guide/shortcuts/apda283236d7/ios).
Check the exact title and editor before interacting; stop if the wrong entry,
a permission prompt, or an inaccessible editor is shown. Do not edit or save
changes. Inspect all five actions against the generated candidate: Start
(the installed app identity), Get Dictionary from Start output, Get Value
for `taskId` from that dictionary, Advance with the extracted Magic Variable
as text and fixed `status.read`, and Advance with the same variable and fixed
`finish`. Both `finishAfterRead` switches must be off. A count of five or a
matching name is insufficient. Verify the variable's source, not its label.
If the editor cannot establish the binding, record it as unverified. A Mac
`shortcuts view` may inspect a synchronized copy, not prove iPhone identity.

Only with separate owner consent, the editor's supported Export File option
can save just this entry privately. Apple sharing may submit a copy for
validation or include contact information; do not create an iCloud sharing
link or publish the export. A signed wrapper need not be a directly readable
plist. Compare decoded action semantics only if a readable representation is
available through supported means; otherwise retain editor-only evidence.
Keep the existing library intact; no database extraction or reimport.

After an explicit owner-authorized single local-only run, compare the targeted
own-app journal before/after (no concurrent status runs). An unchanged ID is
unknown, a new pending ID is not a completion, and `readAttempted` is uncertain.
For a finished new ID, check the creation time against the attempt window and
call `iphone_shortcut_result` with that exact ID. An old ID, even if its own
historical lookup succeeds, cannot prove this attempt. If the Shortcut exposes
a return value, require its task ID to agree; journal correlation alone does
not prove the result was displayed or that Siri/ChatGPT executed the Shortcut.
No automatic retry, no personal data output and no reminder write.

### Offline comparison of a readable private export

If the owner has already authorized an export of just this entry and it is a
readable plist, compare it with a fresh unsigned candidate generated from the
actual signed app build (not another arbitrary exported file):

```bash
python3 scripts/shortcuts/compare_status_loop.py \
  --candidate /private/fresh-unsigned.shortcut \
  --observed /private/owner-export.shortcut
```

This read-only diagnostic checks the complete parsed five-action definition,
including signing identity fields, parameter types, fixed action replies,
UUID uniqueness and the exact source of both text tokens. It allows only
consistent action UUID renaming, not other metadata/encoding differences.
Only fixed result flags are printed; neither file is modified. An opaque
signed wrapper, duplicate plist keys, unexpected metadata, additional actions
or any unsupported representation remains unverified. A match does not
attest the signature, installed identity, system execution or visible output;
no automatic import, export, execution or approval follows from it.

### Freshness boundary for the built-in App Shortcut probe

The optional host-side system probe (`plugins/iphone-connect/scripts/system-shortcut-probe.py`)
checks the same journal twice: before navigation and again immediately before
status dispatch. Any changed identity, timestamp, stage, appearance or
disappearance blocks the status tap; navigation alone is not a status run.
A completion must have a different task ID, a creation timestamp newer than
any baseline and inside the actual dispatch-to-observation window. There is
no clock-skew grace period; unsynchronized clocks or observed rollback leave
the outcome unverified. Keep all other status runs stopped during the test:
these checks and the exact-ID MCP lookup are correlation, not an atomic
cross-process lock or proof of the origin of a concurrent task. The probe
still targets only the built-in App Shortcut, not the five-action library
entry. It never retries an uncertain action.
