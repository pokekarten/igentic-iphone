#!/usr/bin/env python3
"""Privacy-safe, read-only discovery gate for a physical iPhone on Xcode 27.

This never installs apps, mounts a developer image, opens a tunnel, takes a
screenshot, sends input or prints identifiers. Reachability is not UI control.
"""
from __future__ import annotations

import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile


def unique_object(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError("duplicate discovery JSON field")
        result[key] = value
    return result


def require_successful_coredevice_envelope(payload):
    # Older result-only fixtures remain supported; explicit failure must not
    # be promoted to readiness by a partial device list.
    if "info" in payload:
        info = payload["info"]
        if not isinstance(info, dict) or info.get("outcome") != "success":
            raise ValueError("unverified CoreDevice outcome")


def coredevice_summary(payload: dict) -> dict:
    if not isinstance(payload, dict) or not isinstance(payload.get("result", {}), dict):
        raise ValueError("Invalid CoreDevice response")
    require_successful_coredevice_envelope(payload)
    rows = payload.get("result", {}).get("devices", [])
    if not isinstance(rows, list):
        raise ValueError("Invalid CoreDevice device list")
    connections = []
    for row in rows:
        if not isinstance(row, dict):
            raise ValueError("Invalid CoreDevice device entry")
        hardware = row.get("hardwareProperties", {})
        connection = row.get("connectionProperties", {})
        if not isinstance(hardware, dict) or not isinstance(connection, dict):
            raise ValueError("Invalid CoreDevice nested device fields")
        if (hardware.get("platform") == "iOS"
                and hardware.get("reality") == "physical"
                and hardware.get("deviceType") == "iPhone"):
            connections.append(connection)
    # A candidate must satisfy every requirement on one physical device.
    # Combining properties from separate devices would be a false positive.
    wireless_paired_tunnel_count = sum(
        c.get("pairingState") == "paired"
        and c.get("transportType") == "localNetwork"
        and c.get("tunnelState") in ("connected", "available", "active")
        for c in connections
    )
    return {
        "physical_wireless_tunnel_paired": wireless_paired_tunnel_count > 0,
        "physical_wireless_iphone_count": wireless_paired_tunnel_count,
        "physical_registered": bool(connections),
        "physical_paired": any(c.get("pairingState") == "paired" for c in connections),
        "physical_network_transport": any(
            c.get("transportType") == "localNetwork" for c in connections
        ),
        "physical_tunnel_available": any(
            c.get("tunnelState") in ("connected", "available", "active")
            for c in connections
        ),
    }


def mobilecli_summary(payload: dict) -> dict:
    if not isinstance(payload, dict) or payload.get("status") != "ok":
        raise ValueError("mobilecli did not return ok")
    data = payload.get("data", {})
    if not isinstance(data, dict):
        raise ValueError("mobilecli data is not an object")
    devices = data.get("devices", [])
    if not isinstance(devices, list) or any(not isinstance(x, dict) for x in devices):
        raise ValueError("mobilecli devices is not a list of objects")
    # The CLI command explicitly filters by platform=ios and type=real.
    # Count only, never print device names, serials, IDs or UI contents.
    return {"mobilecli_real_discovered": bool(devices), "mobilecli_real_count": len(devices)}


def coredevice_probe() -> dict:
    if not shutil.which("xcrun"):
        return {"error": "xcrun_missing"}
    with tempfile.TemporaryDirectory(prefix="igentic-device-probe-") as temp_dir:
        output_file = Path(temp_dir) / "devices.json"
        try:
            completed = subprocess.run(
                ["xcrun", "devicectl", "list", "devices", "--json-output", str(output_file)],
                capture_output=True, timeout=25, check=False,
            )
            if completed.returncode != 0:
                return {"error": "coredevice_failed"}
            return coredevice_summary(json.loads(output_file.read_text(), object_pairs_hook=unique_object))
        except subprocess.TimeoutExpired:
            return {"error": "coredevice_timeout"}
        except (OSError, ValueError, KeyError, TypeError):
            return {"error": "coredevice_invalid_response"}


def mobilecli_probe() -> dict:
    cli = shutil.which("mobilecli")
    if cli:
        command = [cli, "devices", "--platform", "ios", "--type", "real"]
    elif shutil.which("npm"):
        # Never install or update a package just to run a discovery check.
        command = [
            "npm", "exec", "--offline", "--yes", "--package=mobilecli@1.0.24",
            "--", "mobilecli", "devices", "--platform", "ios", "--type", "real",
        ]
    else:
        return {"error": "mobilecli_missing"}
    try:
        completed = subprocess.run(
            command, capture_output=True, timeout=25, check=False,
            env={**os.environ, "MOBILEMCP_DISABLE_TELEMETRY": "1"},
        )
        if completed.returncode != 0:
            return {"error": "mobilecli_failed_or_not_cached"}
        return mobilecli_summary(json.loads(completed.stdout, object_pairs_hook=unique_object))
    except subprocess.TimeoutExpired:
        return {"error": "mobilecli_timeout"}
    except (OSError, ValueError, KeyError, TypeError):
        return {"error": "mobilecli_invalid_response"}


def readiness(coredevice: dict, mobilecli: dict) -> dict:
    core_count = coredevice.get("physical_wireless_iphone_count")
    cli_count = mobilecli.get("mobilecli_real_count")
    discoverable = (
        type(core_count) is int and core_count == 1
        and type(cli_count) is int and cli_count == 1
        and coredevice.get("physical_wireless_tunnel_paired") is True
        and mobilecli.get("mobilecli_real_discovered") is True
        and "error" not in coredevice and "error" not in mobilecli
    )
    return {
        "coredevice": coredevice,
        "mobilecli": mobilecli,
        "wireless_discovery_candidate": discoverable,
        "wireless_screen_control_verified": False,
        "note": (
            "Single-candidate discovery only; cross-tool identity is not proven. A separate, explicitly authorized no-cable "
            "screenshot/UI-tree/tap test is required for control proof."
        ),
    }


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--require-wireless-candidate", action="store_true",
        help="exit 2 unless both discovery tools agree on a network-reachable device",
    )
    args = parser.parse_args()
    result = readiness(coredevice_probe(), mobilecli_probe())
    print(json.dumps(result, sort_keys=True))
    return 2 if args.require_wireless_candidate and not result["wireless_discovery_candidate"] else 0


if __name__ == "__main__":
    sys.exit(main())
