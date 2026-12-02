# Physical KI Loop acceptance (single model turn)

The signed PONG Link proves a chat launch, not a return channel (PR #436).
Build 16 at e8caf587225890f7e34b3d2c3cac3f147250846b already has the
ticket and receive intents. No native change or new installation is needed
for this host-only test. Apple documents Use Model with Extension Model
(ChatGPT), text output and Magic Variables:
https://support.apple.com/en-az/guide/shortcuts/tpg3vrvwmclv/10.0/ios/27

## Resume on the home network

1. On the Mac, use `python3 scripts/iphone_wireless_readiness.py --require-wireless-candidate`.
   If wireless discovery does not agree, use the USB fallback and run
   `python3 scripts/iphone_usb_readiness.py --require-usb-candidate`. A reachable
   device is not proof of shortcut execution. Do not start a relay or change
   networking to get around a failed preflight.
2. Confirm installed Build 16 and owner access to its app container. Keep
   the existing app and shortcuts in place. If build identity or a read-only
   journal copy cannot be verified, stop before a model call and record what
   was missing. Do not clear existing private state to create a baseline.
3. Run the single-turn procedure below. Only after independent verification,
   use the in-app follow-up procedure. Record each result separately:
   discovery, provider execution observed, journal correlation and follow-up
   isolation. Only the sanitized outcomes and tested build belong in GitHub.

## Inspect and run one turn

Inspect the existing owner-installed "iGentic KI Loop" editor before Play.
If absent, create it using the supported editor, with owner consent. Never
overwrite the PONG Link or guess Apple's private action serialization.

1. iGentic KI-Auftragspaket lesen (one call).
2. Get Dictionary from that result.
3. Get Value for taskId in that dictionary (text Magic Variable).
4. Get Value for prompt in the SAME dictionary (text Magic Variable).
5. Modell verwenden / Use Model: Extension Model / ChatGPT, Follow Up off,
   Text output, input ONLY the prompt from step 4. No clipboard, URL, status,
   attachments, chat history or task ID.
6. iGentic KI-Antwort übernehmen: answer = raw response Magic Variable from
   step 5, Auftrags-ID = unchanged taskId from step 3. Never re-read the ID,
   parse it out of the model answer, hardcode it, or use the receipt as answer.
7. Optional local Show Result bound directly to step 5, not step 6, for
   independent observation. For the physical test only, a local Show Result
   of step 3 before step 5 may be used to record the exact ticket ID. Also
   capture the raw output of step 1 (ticket.json) and the exact text of the
   Magic Variable bound to step 5 (model-input.txt), locally only, using the
   same execution. Inspect the actual binding in the editor: observing a
   variable alone does not establish that the model received it. No trailing
   newline may be added to model-input.txt. These observations are not a
   provider attestation; do not enter the expected answer manually.

Use a fresh synthetic challenge from `python3 scripts/shortcuts/verify_ki_loop.py new`.
Keep all other KI runs stopped. Record Unix time START before preparing that
task in iGentic. Do not clear an existing private task without owner review.
Independently copy only the own-app journal
Library/Application Support/iGentic/shortcut-ai-exchange-v1.json
after preparation and BEFORE running the shortcut (before.json).
Record DISPATCH time immediately before Play. Observe actual ChatGPT selection
and actual response; record response independently from the model-output
display as observed.txt, never from the journal or expected answer. Record
the ticket variable and the two input observations separately, without
reconstructing them from the journal or expected prompt. After one run copy the same journal to
after.json via the existing authorized CoreDevice read path, then record END.
All times must use synchronized clocks. Keep copies in a private local
directory (umask 077); no private data, no raw journal in GitHub.

    python3 scripts/shortcuts/verify_ki_loop.py verify \
      --before /private/test/before.json --after /private/test/after.json \
      --task "$TASK" --ticket-id "$TICKET_ID" --observed /private/test/observed.txt \
      --ticket /private/test/ticket.json --model-input /private/test/model-input.txt \
      --start "$START" --dispatch "$DISPATCH" --end "$END"

TASK is the exact newly generated instruction; TICKET_ID is the actual
lowercase variable, not a new UUID. Verifier checks the unchanged journal
identity, original task, creation/answer timestamps, 30-minute expiry,
freshness window, full schema-1 ticket, exact Build 16 prompt wrapper, and
arithmetic challenge against the separately observed model output. Captured
model input must match the ticket prompt exactly: the ID and the whole JSON
package are rejected as model input. This checks captured local evidence,
not network traffic; actual editor binding and provider execution must still
be observed independently. It does NOT certify ChatGPT origin. End-to-end PASS requires
both actual observed ChatGPT execution and journalCorrelation=PASS. A
synthetic offline fixture, URL, receipt, or old answer is insufficient.

If ChatGPT is missing, unavailable, prompts for consent, the editor cannot
bind the output, or the result is uncertain, stop and record the precise
step; do not substitute Apple models or retry. A manual copy can be a
separate owner-reviewed fallback, never an automated-pass claim. No API,
remote write, provider/account change, or new permissions are required by
the verifier. Existing native rejection tests remain unchanged.

Host-only tests: `python3 -m unittest discover -s scripts/shortcuts -p 'test_verify_ki_loop.py'`.

## Verify an explicit follow-up (optional, after the first PASS)

Keep the first turn's independently captured `after.json` and END. Do not
replace a private exchange: use only the completed synthetic test in the
iGentic inbox. Record the second START, generate a fresh challenge with
`verify_ki_loop.py new`, enter it in **Nächste Frage oder Aufgabe**, and
confirm **Ersetzen und lokal vorbereiten**. Repeat the same shortcut and
independent evidence capture once, saving the second turn in a separate
private directory. The new prompt must contain only the second task, never
the previous answer or ID.

Run the same `verify` command with the second turn's arguments, plus
`--previous-after /private/turn1/after.json --previous-end "$FIRST_END"`.
`followUpIsolation=PASS` confirms a fresh challenge marker, a distinct
ticket ID, nonoverlapping evidence windows, and a matching new journal
response and model input. The first turn still needs its own successful
verification. The command does not prove which UI action created the second
ticket or which model executed either turn; observe both independently.

## Optional local editor scaffold

If the existing iPhone KI Loop is absent, the new helper can prepare only
the four local actions (ticket, dictionary, taskId, prompt), using the
same signed-app identity and candidate token encoding as the status factory.
It first checks the real build metadata for both KI ticket and answer
intents, including the two required String parameters and background mode.

    python3 scripts/shortcuts/ki_loop_scaffold.py --metadata /path/to/iGentic.app/Metadata.appintents/extract.actionsdata

    python3 scripts/shortcuts/ki_loop_scaffold.py --app /path/to/iGentic.app --output /private/new/ki-loop-unsigned.shortcut

The second command requires the existing signed app and a new path in a
private directory. It does not sign, import or run anything. This is a
candidate encoding, not an accepted Apple workflow. Inspect it, then use
the supported Apple signing/import flow only with owner consent (see README).
It has the separate name "iGentic KI Loop Vorlage"; never replace the PONG
Link or another existing owner shortcut. Open its editor without Play.
Confirm both extracted variables refer to the same dictionary. Add Use
Model / ChatGPT with prompt only, then the native receiver with the actual
model output and original ID. Add the separate local observations from
the acceptance procedure above; review all bindings before one test run.
Rename the completed shortcut to "iGentic KI Loop" only if that name is
not already in use. No private action serialization is invented for ChatGPT;
the owner editor must supply it. The scaffold alone has no provider or
receiver and cannot qualify an acceptance pass.

Fixture tests: `python3 -m unittest discover -s scripts/shortcuts -p 'test_ki_loop_scaffold.py'`.

## Offline host exchange (not device/provider acceptance)

The portable `iGenticAgentCLI` now uses the same exchange store through a
host-only adapter. It accepts a manually supplied response from any provider
and never executes model text. Use only a
trusted existing owner-private directory (`mkdir -m 700`), synthetic inputs,
and a private terminal. The separate journal is `host-ki-exchange-v1.json`;
this is not the phone's journal and is never synchronized automatically.

    swift build --package-path ios --product iGenticAgentCLI
    CLI="$(swift build --package-path ios --show-bin-path)/iGenticAgentCLI"
    STATE="$(mktemp -d)"
    TICKET="$(printf '%s' 'Synthetische Aufgabe' | "$CLI" ki-begin "$STATE")"
    TASK_ID="$(printf '%s' "$TICKET" | python3 -c 'import json,sys; print(json.load(sys.stdin)["taskId"])')"
    "$CLI" ki-status "$STATE"

Use the actual ID from the ticket, retain it locally and pass only the prompt
text if manually selecting an approved model. For an offline test, supply a
fixture instead (not a provider response):

    printf '%s' 'IGENTIC-HOST-FIXTURE' | "$CLI" ki-receive "$STATE" "$TASK_ID"
    "$CLI" ki-review "$STATE"
    printf '%s' 'Neue synthetische Aufgabe' | "$CLI" ki-followup "$STATE" "$TASK_ID"

The follow-up requires the current answered ID, creates a new ID, and replaces
rather than forwards the old answer. `ki-status` emits only stage and ID;
`ki-ticket` reads the existing pending ticket without redispatch; `ki-review`
explicitly reveals locally stored text. `ki-discard STATE ID pending|answered`
requires the matching ID and stage and does not remove a changed exchange.
An expired pending task is discardable with `pending`. If output delivery
fails, inspect status; do not blindly repeat the mutation. Do not pipe entire
ticket JSON to a provider. No credentials or raw evidence belong in GitHub.

The host process smoke tests cover the two-turn exchange and failure paths.
They do not establish native iPhone or actual model execution.

### Explicit local model adapter

On an eligible Mac with Apple Foundation Models available, the owner can
request one local inference for the pending ID:

    "$CLI" ki-run-apple "$STATE" "$TASK_ID"

Use a new pending ticket, not an already answered one. The adapter receives
only the prompt, uses an empty tool list, limits output to 256 model tokens,
and saves only a validated response under the original ID. The runtime's
existing capability, availability, privacy and execution-kind admission
rules apply. A separate advisory lock excludes simultaneous automatic runs;
manual owner changes remain possible and the original ID/expiry is checked
again before committing. A cancelled or over-120-second result is rejected;
this is an admission deadline, not a hard inference timeout. No automatic
fallback, retry, provider download, command execution or external delegation.
Inspect status after any failure before explicitly choosing another attempt.

Linux has no Apple runtime: it must fail closed without modifying the task.
The generic adapter contract is for trusted in-process local implementations,
not model-chosen plugins or a sandbox for arbitrary third-party code. Fixture
adapter tests prove the exchange wiring, not model quality or physical device
inference. The Apple framework path requires an eligible Mac and has not been
exercised by the Linux tests.

### Open-weight host transport probe (synthetic only)

If the owner already operates a trusted offline Ollama daemon at
`127.0.0.1:11434`, with `qwen3:4b` or `qwen3.5:4b` installed locally, the
same exchange now supports a single synthetic model probe. Do not start a
cloud-backed or forwarding daemon. No model or daemon is downloaded by iGentic.

    STATE="$(mktemp -d)"
    TICKET="$(printf '%s' 'Synthetischer Ollama-Test: Antworte nur mit PONG.' | "$CLI" ki-begin "$STATE")"
    TASK_ID="$(printf '%s' "$TICKET" | python3 -c 'import json,sys; print(json.load(sys.stdin)["taskId"])')"
    "$CLI" ki-run-ollama-probe "$STATE" "$TASK_ID" qwen3:4b
    "$CLI" ki-review "$STATE"

Only this exact public synthetic task is admitted; arbitrary owner prompts
are refused. The request uses the fixed loopback API, system `/usr/bin/curl`
(no shell, config file, proxy, redirects, inherited environment or credentials),
64 prediction tokens, 90-second transfer limit and 64 KiB response bound.
The reply must be a completed response from the selected model label with
text `PONG` (surrounding whitespace allowed); the original ticket's receipt
and expiry checks still apply. The model label and a valid response do not
attest weight provenance or actual local computation. Fixture tests use no
real model; actual Qwen quality, model residency and physical iPhone inference
remain separate checks. No fallback or automatic retry; inspect status on
failure. The ordinary Apple adapter and manual exchange are unchanged.

Optional transport regression using a fixture instead of Ollama (requires
port 11434 to be free; the test binds it before dispatch):

    python3 scripts/smoke_ollama_loopback.py "$CLI"

This tests the actual executable and HTTP boundary, including refusal of
redirects, HTTP failure, oversized and incorrect replies, nonfixture tasks,
and proxy-environment isolation. It never uses an existing daemon.
