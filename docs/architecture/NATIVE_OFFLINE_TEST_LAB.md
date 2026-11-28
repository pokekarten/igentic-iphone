# Native offline test laboratory V1

Goal: iGentic should be useful offline and easy to develop and diagnose offline.
In Agent Home > Direkt öffnen > Offline-Testlabor, the owner starts a fixed
suite. The same code runs in the portable Swift tests and the native app.
No model inference, no remote task, network request, personal file inspection,
or automatic report upload is part of this suite.

## Cases

- navigation: known deterministic route.
- ambiguousNavigation: unsupported mixed action fails closed.
- resourceStop: synthetic critical thermal state suspends model admission.
- journalFixture: real diagnostic workflow and journal, synthetic observations;
  reopen an isolated journal and verify matching completion and zero model turns.
- rejectedProposal: synthetic premature finish must be rejected.
- deviceDiagnostic: real native read-only diagnostic with a separate temporary
  journal and no inference; unavailable on non-iOS hosts. A simulator result
  is not physical-device evidence.

The synthetic resource-stop check does not heat a device or measure memory.
Read-only diagnosis completion does not prove that every OS reading was
available; no actual observations are exported. No networking monitor is
installed, so the suite does not establish whether the radio is disabled.
These tests do not qualify Apple or Qwen inference, OCR, Speech, or other
tools not exercised here.

## Reports and local retrieval

Schema 1, run UUID, ISO-8601 time, host/simulator/ios environment, numeric OS
version, numeric app build (or unknown), fixed case IDs, pass/fail/unavailable,
monotonic duration in microseconds. The build number is not a source SHA:
the operator must separately associate the exact built revision. Durations
are end-to-end case measurements, not token throughput or energy usage.
No prompts, notes, raw errors, device identifiers or report content.
The newest ten completed runs are retained in the private app container
under iGentic/OfflineTestLab/history-v1.json, using atomic protected writes
on iOS. The next successful append evicts the oldest. Corrupt or oversized
history is not overwritten. Temporary journals are isolated from real tasks
and removed on normal return; process termination may leave scratch data.
History is a cooperative foreground single-process store, not a durable
multi-process transaction log or backup exclusion claim.

Select a saved result to inspect it or explicitly share its JSON text via the
system share sheet. No automatic transfer to GitHub or external AI. Review
metadata before sharing. Cancellation or leaving the active scene suppresses
publication of a new report when observed before the synchronous append.

## Acceptance

Build the actual iOS UI. Open the screen, start the suite with resident app
resources and airplane mode plus Wi-Fi off, inspect each row, share the JSON
only on explicit request. Run twice, restart and inspect both saved results.
Repeat on the simulator with a distinct environment label. Check cancellation
and history read failure. Record exact source revision separately.

Next: add bounded fixture suites for workspace, PDF/OCR and controller modes,
separate local model benchmark cases with model revision, actual output
qualification, latency, memory and thermal snapshots. Use the same typed
report schema or explicitly migrate it. No arbitrary scripts, remote test
executor, production journal writes, or external provider are required.

## Offline report analysis on any Python host

Save the explicitly shared JSON text as a UTF-8 file outside the public
repository. No Mac, network, extra package or service is required:

```sh
python3 scripts/analyze_offline_test_lab.py latest.json
python3 scripts/analyze_offline_test_lab.py latest.json --baseline earlier.json
python3 -m unittest discover -s scripts -p 'test_analyze_offline_test_lab.py' -v
```

The analyzer checks the exact version-1 fields, fixed test sequence, report
and file size, duplicate keys/IDs and allowed metadata values. It reads
the first report in each newest-first array. It reports passed, failed and
unavailable separately, identifies previously passing tests which fail or
become unavailable, and shows duration deltas only when both outcomes
passed. Different environment or OS version and repeated run IDs cannot
be compared. Same OS/environment is necessary but not sufficient for
performance comparison: device, thermal state, revision and identical
conditions are not proven by this schema. Exit codes: 0 for successful
analysis without newly regressed cases (not a release gate), 1 for a
detected regression in comparison, 2 for invalid/unreadable input or
incompatible comparison. No raw rejected input is printed. The existing
Linux CI validates the analyzer on synthetic reports. Real exports from
a physical device are still needed; no report is automatically uploaded.
