#!/usr/bin/env bash
# Validate the actual consolidated checkout or source ZIP, never retired PR refs.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work="$(mktemp -d "${TMPDIR:-/tmp}/igentic-integration.XXXXXXXX")"
simulator_udid=""
cleanup() {
  if [[ -n "$simulator_udid" ]]; then
    xcrun simctl shutdown "$simulator_udid" >/dev/null 2>&1 || true
    xcrun simctl delete "$simulator_udid" || true
  fi
  rm -rf -- "$work"
}
trap cleanup EXIT

cd "$root"
echo 'INTEGRATED_ACCEPTANCE=starting (current source tree)'
python3 scripts/validate_repo_structure.py
python3 scripts/validate_ios27_baseline.py
python3 scripts/validation_summary.py

cd ios
if ! swift test --jobs 2 --scratch-path "$work/scratch" >"$work/swift-tests.log" 2>&1; then
  echo 'INTEGRATED_SWIFT_TESTS=failed'
  tail -n 25 "$work/swift-tests.log"
  exit 1
fi
echo 'INTEGRATED_SWIFT_TESTS=passed'
grep -E 'Executed [0-9]+ tests, with 0 failures' "$work/swift-tests.log" | tail -n 1 || true

# Both probe switches must be disabled, even if inherited from the shell.
IGENTIC_RUN_LOCAL_MODEL_PROBE=0 IGENTIC_RUN_LOCAL_REMINDER_DRAFT_PROBE=0 \
  swift run --jobs 2 --scratch-path "$work/scratch" AppleOnDeviceProposalProbe >"$work/optout.log" 2>&1
opt_out_result="$(grep '^LOCAL_MODEL_PROBE=' "$work/optout.log" || true)"
if [[ "$opt_out_result" != 'LOCAL_MODEL_PROBE=skipped (explicit opt-in required)' ]]; then
  echo 'INTEGRATED_DEFAULT_MODEL_PROBE=unexpected-output' >&2
  exit 1
fi
echo 'INTEGRATED_DEFAULT_MODEL_INFERENCE=skipped'

if [[ "${IGENTIC_RUN_LOCAL_MODEL_PROBE:-0}" == "1" ]]; then
  IGENTIC_RUN_LOCAL_MODEL_PROBE=1 IGENTIC_RUN_LOCAL_REMINDER_DRAFT_PROBE=0 \
    swift run --jobs 2 --scratch-path "$work/scratch" AppleOnDeviceProposalProbe >"$work/optin.log" 2>&1
  # The probe exits zero even on modelUnavailable or generationFailed.
  # A requested inference is accepted only with the explicit reviewed marker.
  if [[ "$(grep '^LOCAL_MODEL_PROBE=' "$work/optin.log" || true)" != 'LOCAL_MODEL_PROBE=reviewed' ]]; then
    echo 'INTEGRATED_LOCAL_MODEL_PROBE=not-reviewed'
    grep '^LOCAL_MODEL_PROBE=' "$work/optin.log" || true
    exit 1
  fi
  echo 'INTEGRATED_LOCAL_MODEL_PROBE=reviewed'
  grep '^LOCAL_MODEL_' "$work/optin.log" || true
fi

if [[ "${IGENTIC_RUN_SIGNED_SIMULATOR_TEST:-0}" == "1" ]]; then
  command -v xcodebuild >/dev/null
  command -v xcrun >/dev/null
  version_output="$(xcodebuild -version)"
  version="$(printf '%s\n' "$version_output" | sed -nE 's/^Xcode (27[.][0-9]+)([.][0-9]+)?$/\1/p' | head -1)"
  [[ -n "$version" ]] || { echo 'Matching Xcode 27 required' >&2; exit 1; }
  json="$(xcrun simctl list devices available -j)"
  source_udid="$(printf '%s' "$json" | python3 "$root/scripts/select_ios27_simulator.py" --match-runtime "$version")"
  spec="$(printf '%s' "$json" | python3 -c '
import json, sys
for runtime, devices in json.load(sys.stdin).get("devices", {}).items():
    for device in devices:
        if device.get("udid") == sys.argv[1]:
            kind = device.get("deviceTypeIdentifier", "")
            if kind.startswith("com.apple.CoreSimulator.SimDeviceType.iPhone-") and runtime.startswith("com.apple.CoreSimulator.SimRuntime.iOS-"):
                print(kind, runtime)
                sys.exit(0)
sys.exit("Selected simulator lacks a usable iPhone type/runtime")
' "$source_udid")"
  read -r device_type runtime_id <<< "$spec"
  # Never target or shut down an already-booted/shared simulator.
  simulator_udid="$(xcrun simctl create "iGentic-acceptance-$(basename "$work")" "$device_type" "$runtime_id")"
  [[ "$simulator_udid" =~ ^[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}$ ]] || { simulator_udid=""; exit 1; }
  if ! xcodebuild -project "$root/app/iGenticDiagnostics/iGenticDiagnostics.xcodeproj" \
    -scheme iGenticDiagnostics -configuration Debug \
    -destination "platform=iOS Simulator,id=$simulator_udid" \
    -derivedDataPath "$work/derived" -parallel-testing-enabled NO \
    -only-testing:iGenticDiagnosticsUITests/DiagnosticsUITests \
    -only-testing:iGenticDiagnosticsUITests/iGenticAppIntentsTests \
    CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY=- -jobs 2 test >"$work/ios-system-test.log" 2>&1; then
    echo 'INTEGRATED_SIGNED_SIMULATOR_TEST=failed'
    tail -n 25 "$work/ios-system-test.log"
    exit 1
  fi
  grep -Eq '\*\* TEST( EXECUTE)? SUCCEEDED \*\*' "$work/ios-system-test.log"
  echo 'INTEGRATED_SIGNED_SIMULATOR_TEST=passed'
fi
echo 'INTEGRATED_ACCEPTANCE=passed'
