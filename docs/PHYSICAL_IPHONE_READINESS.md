# Read-only physical iPhone readiness

`scripts/check-physical-iphone-readiness.py` uses structured CoreDevice JSON to check for a physical iOS iPhone with a paired and connected or available tunnel on the same device. Simulators and other Apple hardware do not count. Its output does not include device
identifiers, hostnames, serial numbers, Apple IDs, contacts, or files.

This is a diagnostic check, not a pairing, signing or deployment workflow.
It never runs `simctl install`, launches apps, modifies iOS settings, or
requests data from a device.

## Run on the authorized Mac

```bash
python3 scripts/check-physical-iphone-readiness.py
python3 scripts/check-physical-iphone-readiness.py --json
python3 -m unittest discover -s tests -p 'test_physical_iphone_readiness.py'
```

Exit code 0 means a paired physical iPhone has an available or connected tunnel: **ready for
a test attempt**, not proof that deployment signing, device trust,
Developer Mode or App Intents will work. Exit code 2 means no qualifying
physical iPhone; exit code 3 means the local diagnostic command or
saved input failed. Duplicate JSON fields (including escaped spellings) and an explicit
CoreDevice `info` envelope without `outcome=success` are rejected, even when
a partial device list looks ready. Older result-only fixtures remain supported.

For offline, synthetic reproduction without contacting the phone:

```bash
python3 scripts/check-physical-iphone-readiness.py --fixture example.json
```

If the physical phone does not have an available tunnel, first check the USB-C
cable/connection, unlock the phone, respond to any visible **Trust This
Computer** prompt, and examine Xcode's **Window > Devices and
Simulators** panel for an explanatory pairing or Developer Mode message.
These require the owner's participation and must not be bypassed by scripts.
After the owner resolves any device-side prompt, rerun the readiness
check, then separately attempt a **signed** development-device build.

## Optional USB and Wi-Fi discovery checks

```bash
python3 scripts/iphone_usb_readiness.py --require-usb-candidate
python3 scripts/iphone_wireless_readiness.py --require-wireless-candidate
python3 -m unittest discover -s scripts -p 'test_iphone_*_readiness.py'
```

These narrower probes additionally require an existing MobileCLI installation or
cached package; missing dependencies are reported, not automatically installed.
For a Wi-Fi candidate, CoreDevice must report exactly one paired physical iPhone
with an available local-network tunnel, and MobileCLI must report exactly one
real iOS device. iPads, simulators, missing device types, ambiguous counts and
malformed responses do not establish readiness. The two counts do not prove
cross-tool identity: verify the authorized target privately before any device
operation. No discovery result establishes UI control or authorization.

All examples/tests use synthetic identifiers and do not capture raw
`devicectl` output in repo artifacts. CI may run the parser tests on
Linux or macOS without attached iPhone hardware.
