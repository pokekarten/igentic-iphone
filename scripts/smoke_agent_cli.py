#!/usr/bin/env python3
"""Exercise the built portable agent as a separate process, with synthetic notes only.

Usage: python3 scripts/smoke_agent_cli.py /path/to/iGenticAgentCLI
No model, network, real user files, or device access is needed.
"""
import argparse
import json
from pathlib import Path
import subprocess
import tempfile
import unittest
import uuid


class AgentCLISmoke(unittest.TestCase):
    binary: Path
    note = b"Budget 42\nRaum Zeder\n"

    def setUp(self):
        temp = tempfile.TemporaryDirectory(prefix="igentic-cli-smoke-")
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.state = self.root / "state"
        self.workspace = self.root / "notes"
        self.state.mkdir(mode=0o700)
        self.workspace.mkdir(mode=0o700)
        (self.workspace / "a.txt").write_bytes(self.note)

    def tearDown(self):
        self.assertEqual(list(self.workspace.iterdir()), [self.workspace / "a.txt"])
        self.assertEqual((self.workspace / "a.txt").read_bytes(), self.note)

    def invoke(self, *args, data=None, code=0):
        result = subprocess.run([str(self.binary), *map(str, args)],
                                input=data or "", capture_output=True,
                                text=True, encoding="utf-8", timeout=20)
        self.assertEqual(result.returncode, code, "unexpected CLI exit status")
        return result

    def submit(self, rows, code=0):
        return self.invoke("queue-submit", self.state, self.workspace,
                           data=json.dumps(rows), code=code)

    def reserved(self, result):
        line, = [line for line in result.stderr.splitlines() if line.startswith("reserved=")]
        ids = line.removeprefix("reserved=").split(",")
        self.assertEqual(len(set(ids)), len(ids))
        for value in ids:
            uuid.UUID(value)
        return ids

    def state_jobs(self):
        raw = (self.state / "evidence-queue.json").read_text(encoding="utf-8")
        for forbidden in ("Budget", "Zeder", "Raum", "Absent", str(self.workspace)):
            self.assertNotIn(forbidden, raw)
        return json.loads(raw)["jobs"]

    def test_submit_results_correlate_and_cannot_replay(self):
        result = self.submit([{"mode": "adaptive", "query": "Budget Zeder"},
                              {"mode": "literal", "query": "Raum"}])
        ids = self.reserved(result)
        rows = [json.loads(line) for line in result.stdout.splitlines()]
        self.assertEqual([row["id"] for row in rows], ids)
        self.assertEqual(len(rows), 2)
        self.assertEqual(rows[0]["modes"], ["literal", "allTerms"])
        self.assertIn("[a:1] Budget 42", rows[0]["report"])
        self.assertIn("[a:2] Raum Zeder", rows[1]["report"])
        jobs = self.state_jobs()
        self.assertEqual([job["id"] for job in jobs], ids)
        self.assertEqual([job["status"] for job in jobs], ["completed", "completed"])
        replay = self.invoke("queue-run", self.state, ids[0], self.workspace,
                             "literal", "Budget", code=4)
        self.assertEqual(replay.stdout, "")
        self.assertEqual(self.state_jobs(), jobs)

    def test_partial_failure_requires_explicit_fresh_input(self):
        result = self.submit([{"mode": "literal", "query": "Budget"},
                              {"mode": "literal", "query": "Absent"},
                              {"mode": "literal", "query": "Raum"}], code=4)
        ids = self.reserved(result)
        rows = [json.loads(line) for line in result.stdout.splitlines()]
        self.assertEqual([row["id"] for row in rows], ids[:1])
        self.assertEqual([job["status"] for job in self.state_jobs()],
                         ["completed", "stopped", "pending"])
        refused = self.submit([{"mode": "literal", "query": "Budget"}], code=4)
        self.assertEqual(refused.stdout, "")
        self.assertNotIn("reserved=", refused.stderr)
        next_result = self.invoke("queue-run", self.state, ids[2], self.workspace,
                                  "literal", "Raum")
        self.assertIn("[a:2] Raum Zeder", next_result.stdout)
        self.assertEqual([job["status"] for job in self.state_jobs()],
                         ["completed", "stopped", "completed"])

    def test_invalid_submission_does_not_reserve_or_execute(self):
        for payload in ("not json", "[]", "x" * 8193,
                        '[{"mode":"literal","query":"Budget","path":"other"}]',
                        '[{"mode":"literal","query":"Budget"},{"mode":"literal","query":" "}]'):
            with self.subTest(payload_length=len(payload)):
                result = self.invoke("queue-submit", self.state, self.workspace,
                                     data=payload, code=4)
                self.assertEqual(result.stdout, "")
                self.assertNotIn("reserved=", result.stderr)
                self.assertFalse((self.state / "evidence-queue.json").exists())

    def test_note_excerpt_and_refusals(self):
        result = self.invoke("note-excerpt", self.workspace, "a")
        self.assertIn("[a:1] Budget 42\n[a:2] Raum Zeder", result.stdout)
        self.assertIn("ausgelassen: 0", result.stdout)
        for name in ("absent", "../a"):
            self.assertEqual(self.invoke("note-excerpt", self.workspace, name, code=4).stdout, "")
        missing = self.root / "missing"
        self.assertEqual(self.invoke("note-excerpt", missing, "a", code=4).stdout, "")
        self.assertFalse(missing.exists())
        restricted_workspace = self.root / "restricted"
        restricted_workspace.mkdir(mode=0o700)
        restricted = "".join(("DE", "89", "3704", "0044", "0532", "0130", "00"))
        source = ("Budget 42\n" * 8 + "Konto " + restricted).encode("utf-8")
        note = restricted_workspace / "b.txt"
        note.write_bytes(source)
        blocked = self.invoke("note-excerpt", restricted_workspace, "b", code=4)
        self.assertEqual(blocked.stdout, "")
        self.assertNotIn(restricted, blocked.stderr)
        self.assertEqual(note.read_bytes(), source)
        self.assertEqual(list(restricted_workspace.iterdir()), [note])

    def test_saved_report_verification(self):
        source = self.workspace / "a.txt"
        report = self.workspace / "bericht.txt"
        snapshot = self.invoke("report", self.workspace, "literal", "Budget").stdout.rstrip("\n")
        saved = ("Lokaler Arbeitsbericht (Quellen-Momentaufnahmen, keine KI-Zusammenfassung)\n\n"
                 "Suchauftrag 1\n" + snapshot).encode("utf-8")
        report.write_bytes(saved)
        try:
            self.assertEqual(self.invoke("verify-report", self.workspace, "bericht").stdout.strip(),
                             "checked=1 unchanged=1 changedOrMissing=0")
            source.write_bytes(b"Budget 99\nRaum Zeder\n")
            self.assertEqual(self.invoke("verify-report", self.workspace, "bericht").stdout.strip(),
                             "checked=1 unchanged=0 changedOrMissing=1")
            source.unlink()
            self.assertEqual(self.invoke("verify-report", self.workspace, "bericht").stdout.strip(),
                             "checked=1 unchanged=0 changedOrMissing=1")
            self.assertEqual(report.read_bytes(), saved)
            report.write_bytes(saved.replace(b"[a:1]", b"[../a:1]"))
            self.assertEqual(self.invoke("verify-report", self.workspace, "bericht", code=4).stdout, "")
        finally:
            source.write_bytes(self.note)
            report.unlink()

    def test_owner_private_state_required(self):
        self.state.chmod(0o755)
        result = self.submit([{"mode": "literal", "query": "Budget"}], code=4)
        self.assertEqual(result.stdout, "")
        self.assertNotIn("reserved=", result.stderr)
        self.assertFalse((self.state / "evidence-queue.json").exists())


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("binary", type=Path)
    args = parser.parse_args()
    AgentCLISmoke.binary = args.binary.resolve(strict=True)
    unittest.main(argv=[__file__], verbosity=2)
