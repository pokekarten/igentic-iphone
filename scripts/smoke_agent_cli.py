#!/usr/bin/env python3
"""Exercise the built portable agent as a separate process, with synthetic notes only.

Usage: python3 scripts/smoke_agent_cli.py /path/to/iGenticAgentCLI
No model, network, real user files, or device access is needed.
"""
import argparse
import json
from pathlib import Path
import subprocess
import sys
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

    def test_single_queue_json_matches_batch_contract_and_journal(self):
        added = self.invoke("queue-add", self.state)
        task_id = added.stdout.strip().split()[0].removeprefix("id=")
        uuid.UUID(task_id)
        bad = self.invoke("queue-run", self.state, task_id, self.workspace,
                          "literal", "Budget", "--unknown", code=2)
        self.assertEqual(bad.stdout, "")
        self.assertEqual(self.state_jobs()[0]["status"], "pending")
        result = self.invoke("queue-run", self.state, task_id, self.workspace,
                             "literal", "Budget", "--json")
        row, = [json.loads(line) for line in result.stdout.splitlines()]
        self.assertEqual(set(row), {"id", "report", "modes", "included", "matched"})
        self.assertEqual(row["id"], task_id)
        self.assertEqual((row["included"], row["matched"], row["modes"]), (1, 1, ["literal"]))
        self.assertIn("[a:1] Budget 42", row["report"])
        self.assertNotIn("Budget", result.stderr)
        job, = self.state_jobs()
        self.assertEqual((job["id"], job["status"]), (task_id, "completed"))

    def test_restarted_queue_json_uses_original_task_not_attempt_id(self):
        added = self.invoke("queue-add", self.state)
        task_id = added.stdout.strip().split()[0].removeprefix("id=")
        journal = self.state / "evidence-queue.json"
        record = json.loads(journal.read_text(encoding="utf-8"))
        attempt = str(uuid.uuid4()).upper()
        record["jobs"][0].update(status="running", attempt=attempt, stages=["authorize"])
        # Simulate an interruption using the journal's canonical JSON format.
        # Rejecting differently formatted bytes is an intentional production gate.
        canonical = json.dumps(record, sort_keys=True, separators=(",", ":")).encode("utf-8")
        journal.write_bytes(canonical)
        status = self.invoke("queue-list", self.state).stdout
        self.assertIn(f"id={task_id} status=running attempt={attempt}", status)
        refused = self.invoke("queue-restart", self.state, task_id, str(uuid.uuid4()),
                              self.workspace, "literal", "Raum", "--json", code=4)
        self.assertEqual(refused.stdout, "")
        self.assertEqual(journal.read_bytes(), canonical)
        result = self.invoke("queue-restart", self.state, task_id, attempt,
                             self.workspace, "literal", "Raum", "--json")
        row, = [json.loads(line) for line in result.stdout.splitlines()]
        self.assertEqual(row["id"], task_id)
        self.assertIn("[a:2] Raum Zeder", row["report"])
        job, = self.state_jobs()
        self.assertEqual((job["id"], job["status"]), (task_id, "completed"))
        self.assertNotEqual(job["attempt"], attempt)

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

    def test_ki_exchange_across_processes_with_fresh_followup(self):
        def run(command, *args, **kwargs):
            return self.invoke(command, self.state, *args, **kwargs)
        self.assertEqual(json.loads(run("ki-status").stdout), {"stage": "empty"})
        first = json.loads(run("ki-begin", data="Erster synthetischer Auftrag").stdout)
        self.assertEqual(set(first), {"schema", "taskId", "prompt"})
        self.assertEqual(first["schema"], 1)
        first_id = first["taskId"]
        self.assertEqual(str(uuid.UUID(first_id)), first_id)
        self.assertNotIn(first_id, first["prompt"])
        self.assertEqual(json.loads(run("ki-ticket").stdout), first)
        journal = self.state / "host-ki-exchange-v1.json"
        original = journal.read_bytes()
        self.assertEqual(journal.stat().st_mode & 0o777, 0o600)
        for command, args, data in (("ki-begin", (), "Andere Aufgabe"),
                                    ("ki-receive", (str(uuid.uuid4()),), "Falsche Antwort"),
                                    ("ki-followup", (first_id,), "Zu früh"),
                                    ("ki-review", (), None)):
            self.assertEqual(run(command, *args, data=data, code=4).stdout, "")
            self.assertEqual(journal.read_bytes(), original)
        receipt = run("ki-receive", first_id, data="IGENTIC-HOST-FIXTURE-ONE").stdout
        self.assertNotIn("IGENTIC-HOST-FIXTURE-ONE", receipt)
        self.assertEqual(json.loads(run("ki-status").stdout), {"stage": "answered", "taskID": first_id})
        self.assertEqual(json.loads(run("ki-review").stdout)["answer"], "IGENTIC-HOST-FIXTURE-ONE")
        original = journal.read_bytes()
        for command, args, data in (("ki-receive", (first_id,), "Replay"),
                                    ("ki-discard", (first_id, "pending"), None),
                                    ("ki-ticket", (), None),
                                    ("ki-followup", (str(uuid.uuid4()),), "Falsche ID")):
            self.assertEqual(run(command, *args, data=data, code=4).stdout, "")
            self.assertEqual(journal.read_bytes(), original)
        second = json.loads(run("ki-followup", first_id, data="Zweiter synthetischer Auftrag").stdout)
        second_id = second["taskId"]
        self.assertNotEqual(second_id, first_id)
        self.assertNotIn("IGENTIC-HOST-FIXTURE-ONE", second["prompt"])
        self.assertNotIn(first_id, second["prompt"])
        self.assertEqual(run("ki-receive", first_id, data="Verspätet", code=4).stdout, "")
        self.assertEqual(run("ki-discard", first_id, "answered", code=4).stdout, "")
        run("ki-receive", second_id, data="IGENTIC-HOST-FIXTURE-TWO")
        self.assertEqual(json.loads(run("ki-review").stdout)["answer"], "IGENTIC-HOST-FIXTURE-TWO")
        run("ki-discard", second_id, "answered")
        self.assertEqual(json.loads(run("ki-status").stdout), {"stage": "empty"})
        self.assertFalse(journal.exists())

    def test_ki_exchange_rejects_bad_input_and_unsafe_directories(self):
        journal = self.state / "host-ki-exchange-v1.json"
        for payload in ("", "x" * 2049, "Kontonummer DE89 3704 0044 0532 0130 00", "Hallo\x1b"):
            result = self.invoke("ki-begin", self.state, data=payload, code=4)
            self.assertEqual(result.stdout, "")
            self.assertFalse(journal.exists())
            if payload:
                self.assertNotIn(payload, result.stderr)
        missing = self.root / "missing"
        self.assertEqual(self.invoke("ki-begin", missing, data="Test", code=4).stdout, "")
        self.assertFalse(missing.exists())
        link = self.root / "state-link"
        link.symlink_to(self.state, target_is_directory=True)
        self.assertEqual(self.invoke("ki-begin", link, data="Test", code=4).stdout, "")
        self.state.chmod(0o755)
        self.assertEqual(self.invoke("ki-begin", self.state, data="Test", code=4).stdout, "")
        self.assertFalse(journal.exists())

    def test_ki_expired_task_and_invalid_answer_preserve_state(self):
        first = json.loads(self.invoke("ki-begin", self.state, data="Testauftrag").stdout)
        task_id = first["taskId"]
        journal = self.state / "host-ki-exchange-v1.json"
        original = journal.read_bytes()
        for payload in ("", "x" * 8193, "Text\x1b"):
            self.assertEqual(self.invoke("ki-receive", self.state, task_id, data=payload, code=4).stdout, "")
            self.assertEqual(journal.read_bytes(), original)
        invalid = subprocess.run([str(self.binary), "ki-receive", str(self.state), task_id],
                                 input=b"\xff", capture_output=True, timeout=20)
        self.assertEqual(invalid.returncode, 4)
        self.assertEqual(invalid.stdout, b"")
        self.assertEqual(journal.read_bytes(), original)
        # Age a synthetic journal only; never edit an actual owner journal.
        old = json.loads(original)
        old["createdAt"] -= 1900
        journal.write_text(json.dumps(old))
        expired = journal.read_bytes()
        self.assertEqual(json.loads(self.invoke("ki-status", self.state).stdout),
                         {"stage": "expired", "taskID": task_id})
        self.assertEqual(self.invoke("ki-ticket", self.state, code=4).stdout, "")
        self.assertEqual(self.invoke("ki-receive", self.state, task_id, data="Late", code=4).stdout, "")
        self.assertEqual(journal.read_bytes(), expired)
        self.invoke("ki-discard", self.state, task_id, "pending")
        self.assertFalse(journal.exists())

    def test_ki_apple_unavailable_or_wrong_id_preserves_task(self):
        first = json.loads(self.invoke("ki-begin", self.state, data="Testauftrag").stdout)
        journal = self.state / "host-ki-exchange-v1.json"
        original = journal.read_bytes()
        self.assertEqual(self.invoke("ki-run-apple", self.state, str(uuid.uuid4()), code=4).stdout, "")
        self.assertEqual(journal.read_bytes(), original)
        # Never invoke a real model in CI, even if an Apple host supports it.
        if sys.platform.startswith("linux"):
            self.assertEqual(self.invoke("ki-run-apple", self.state, first["taskId"], code=4).stdout, "")
            self.assertEqual(journal.read_bytes(), original)

    def test_ollama_probe_rejects_nonfixture_task_and_unknown_model(self):
        first = json.loads(self.invoke("ki-begin", self.state, data="Andere synthetische Frage").stdout)
        journal = self.state / "host-ki-exchange-v1.json"
        original = journal.read_bytes()
        for model, code in (("qwen3:4b", 4), ("qwen3:4b-cloud", 2), ("http://example.invalid", 2)):
            self.assertEqual(self.invoke("ki-run-ollama-probe", self.state, first["taskId"], model, code=code).stdout, "")
            self.assertEqual(journal.read_bytes(), original)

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
