import contextlib
import copy
import io
import json
from pathlib import Path
import tempfile
import unittest
import uuid

import analyze_offline_test_lab as lab


def report(environment="host", build="1"):
    return {"schema": 1, "run": str(uuid.uuid4()), "date": "2026-11-28T15:00:00Z",
            "environment": environment, "osVersion": "27.1.0", "appBuild": build,
            "measurements": [{"test": case, "outcome": "unavailable" if environment == "host" and
                              case == "deviceDiagnostic" else "passed", "microseconds": 10}
                             for case in lab.CASES]}


class OfflineLabAnalysisTests(unittest.TestCase):
    def test_summary_separates_unavailable(self):
        self.assertEqual(lab.summarize(report())["counts"],
                         {"passed": 5, "failed": 0, "unavailable": 1})

    def test_compare_failure_and_timing(self):
        old, new = report(build="1"), report(build="2")
        new["measurements"][0]["outcome"] = "failed"
        new["measurements"][1]["microseconds"] = 18
        new["measurements"][2]["outcome"] = "unavailable"
        result = lab.compare(old, new)
        self.assertEqual(result["regressions"], 2)
        self.assertNotIn("durationDeltaMicroseconds", result["changes"][0])
        self.assertEqual(result["changes"][1]["durationDeltaMicroseconds"], 8)
        self.assertNotIn("durationDeltaMicroseconds", result["changes"][-1])

    def test_refuses_cross_environment_os_and_same_run(self):
        old = report()
        for new in (report("ios"), copy.deepcopy(old), dict(report(), osVersion="27.2.0")):
            with self.assertRaises(lab.InvalidReport):
                lab.compare(old, new)

    def test_rejects_unknown_content_and_invalid_measurements(self):
        for bad in (dict(report(), prompt="private"), dict(report(), schema=True),
                    dict(report(), date="2026-02-31T15:00:00Z"), dict(report(), appBuild="secret")):
            with self.assertRaises(lab.InvalidReport):
                lab.validate(bad)
        for key, value in (("microseconds", True), ("microseconds", -1),
                           ("test", "unknown"), ("outcome", "unknown"), ("prompt", "private")):
            bad = report()
            bad["measurements"][0][key] = value
            with self.assertRaises(lab.InvalidReport):
                lab.validate(bad)
        bad = report()
        bad["measurements"][-1]["outcome"] = "passed"
        with self.assertRaises(lab.InvalidReport):
            lab.validate(bad)

    def test_bounded_file_duplicate_keys_and_ids(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "report.json"
            item = report()
            for data in (b" " * (lab.MAX_BYTES + 1), b'[{"schema":1,"schema":1}]',
                         json.dumps([item, item]).encode(), b"[]"):
                path.write_bytes(data)
                with self.assertRaises(ValueError):
                    lab.load(path)
            path.write_text(json.dumps([item]))
            self.assertEqual(lab.load(path), [item])

    def test_cli_exit_codes_and_no_raw_rejected_payload(self):
        with tempfile.TemporaryDirectory() as tmp:
            current, baseline = Path(tmp) / "new", Path(tmp) / "old"
            baseline.write_text(json.dumps([report()]))
            new = report()
            new["measurements"][0]["outcome"] = "failed"
            current.write_text(json.dumps([new]))
            with contextlib.redirect_stdout(io.StringIO()) as output:
                self.assertEqual(lab.main([str(current), "--baseline", str(baseline)]), 1)
            self.assertEqual(json.loads(output.getvalue())["regressions"], 1)
            current.write_text(json.dumps([dict(new, secret="never-display-this")]))
            with contextlib.redirect_stderr(io.StringIO()) as error:
                self.assertEqual(lab.main([str(current)]), 2)
            self.assertNotIn("never-display-this", error.getvalue())


if __name__ == "__main__":
    unittest.main()
