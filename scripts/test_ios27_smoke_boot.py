"""Linux-safe checks for the disposable simulator boot gate (no Apple runtime)."""
from __future__ import annotations

import json
import os
import subprocess
import tempfile
import unittest
from pathlib import Path

SMOKE = Path(__file__).with_name("smoke-ios-simulator.sh")
FAKE_XCRUN = '''#!/usr/bin/env python3
import json, os, pathlib, sys
args = sys.argv[1:]
with open(os.environ["IGENTIC_TEST_LOG"], "a") as f:
    f.write(json.dumps(args) + "\\n")
if args[:2] == ["simctl", "boot"]:
    # The explicit boot call is outside the actual bounded readiness gate.
    sys.exit(0)
if args[:2] == ["simctl", "bootstatus"]:
    sys.exit(int(os.environ["IGENTIC_TEST_BOOTSTATUS"]))
if args[:2] == ["simctl", "launch"]:
    print("org.example.iGenticDiagnostics: 1234")
if args[:2] == ["simctl", "io"]:
    pathlib.Path(args[-1]).write_bytes(b"synthetic screenshot")
'''


class BootGateContract(unittest.TestCase):
    def run_smoke(self, bootstatus):
        with tempfile.TemporaryDirectory() as directory:
            work = Path(directory)
            bin_dir = work / "bin"
            bin_dir.mkdir()
            xcrun = bin_dir / "xcrun"
            xcrun.write_text(FAKE_XCRUN)
            xcrun.chmod(0o755)
            sleep = bin_dir / "sleep"
            sleep.write_text("#!/bin/sh\nexit 0\n")
            sleep.chmod(0o755)
            app = work / "test.app"
            app.mkdir()
            log = work / "calls.jsonl"
            env = {**os.environ, "PATH": str(bin_dir) + os.pathsep + os.environ["PATH"],
                   "APP_PATH": str(app), "SCREENSHOT_PATH": str(work / "test.png"),
                   "IGENTIC_SIMULATOR_UDID": "FAKE-ISOLATED",
                   "BUNDLE_IDENTIFIER": "org.example.iGenticDiagnostics",
                   "IGENTIC_TEST_LOG": str(log), "IGENTIC_TEST_BOOTSTATUS": str(bootstatus)}
            result = subprocess.run(["bash", str(SMOKE)], env=env, capture_output=True,
                                    text=True, timeout=30)
            commands = [json.loads(line) for line in log.read_text().splitlines()]
            return result, commands

    def assert_single_bounded_boot(self, commands):
        self.assertEqual(commands[0], ["simctl", "bootstatus", "FAKE-ISOLATED", "-b"])
        self.assertNotIn(["simctl", "boot", "FAKE-ISOLATED"], commands)
        self.assertEqual(sum(call[:2] == ["simctl", "bootstatus"] for call in commands), 1)

    def test_ready_simulator_completes_smoke(self):
        result, commands = self.run_smoke(0)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assert_single_bounded_boot(commands)
        self.assertEqual(sum(call[:2] == ["simctl", "launch"] for call in commands), 2)
        self.assertIn("smoke test passed", result.stdout)

    def test_readiness_failure_does_not_install_or_launch(self):
        result, commands = self.run_smoke(9)
        self.assertNotEqual(result.returncode, 0)
        self.assert_single_bounded_boot(commands)
        self.assertFalse(any(call[:2] in (["simctl", "install"], ["simctl", "launch"])
                             for call in commands))
        self.assertIn(["simctl", "shutdown", "FAKE-ISOLATED"], commands)
        self.assertNotIn("smoke test passed", result.stdout)


if __name__ == "__main__":
    unittest.main()
