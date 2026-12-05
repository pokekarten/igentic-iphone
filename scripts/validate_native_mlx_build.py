#!/usr/bin/env python3
"""Check unsigned MLX build metadata; not signing or installation evidence."""
import argparse
import plistlib
from pathlib import Path

BASE_ID = "org.example.iGenticDiagnostics"
BASE_PLIST = Path(__file__).resolve().parents[1] / "app/iGenticDiagnostics/iGenticDiagnostics/Info.plist"


def validate(base, built, variant):
    if not isinstance(base, dict) or not isinstance(built, dict):
        raise ValueError("invalid_plist_shape")
    if variant not in {"primary", "preview"}:
        raise ValueError("unsupported_variant")
    primary = variant == "primary"
    expected_id = BASE_ID if primary else BASE_ID + ".mlxpreview"
    expected_name = base["CFBundleDisplayName"] if primary else "iGentic MLX Preview"
    if built.get("CFBundleIdentifier") != expected_id or built.get("CFBundleDisplayName") != expected_name:
        raise ValueError("identity_mismatch")
    if built.get("CFBundleExecutable") != "iGenticDiagnostics" or built.get("CFBundlePackageType") != "APPL":
        raise ValueError("executable_metadata_mismatch")
    if primary:
        # Preserve the exact existing URL registration, not merely its presence.
        routes = base.get("CFBundleURLTypes")
        if not isinstance(routes, list) or not routes or built.get("CFBundleURLTypes") != routes:
            raise ValueError("handoff_mismatch")
    elif "CFBundleURLTypes" in built:
        raise ValueError("unexpected_preview_handoff")
    # The MLX flavor must not change user-facing permission descriptions.
    permission_keys = {k for k in base if k.startswith("NS") and k.endswith("UsageDescription")}
    actual_keys = {k for k in built if k.startswith("NS") and k.endswith("UsageDescription")}
    if permission_keys != actual_keys or any(built[k] != base[k] for k in permission_keys):
        raise ValueError("permission_metadata_mismatch")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("variant", choices=("primary", "preview"))
    parser.add_argument("built_plist", type=Path)
    args = parser.parse_args()
    try:
        with BASE_PLIST.open("rb") as handle:
            base = plistlib.load(handle)
        with args.built_plist.open("rb") as handle:
            built = plistlib.load(handle)
        validate(base, built, args.variant)
    except (OSError, ValueError, KeyError, TypeError, plistlib.InvalidFileException):
        print("Native MLX build metadata: rejected")
        return 2
    print("Native MLX build metadata: verified (unsigned metadata only)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
