import json
import subprocess
import sys
import tempfile
import unittest
import uuid
from pathlib import Path

from verify_ki_loop import APPLE_EPOCH, expected_answer, expected_prompt, journal, new_task, verify, verify_follow_up


class KILoopAcceptanceTests(unittest.TestCase):
    def setUp(self):
        self.task = new_task()
        self.id = str(uuid.uuid4())
        self.answer = expected_answer(self.task)
        self.prompt = expected_prompt(self.task)
        self.ticket = {"schema": 1, "taskId": self.id, "prompt": self.prompt}
        self.before = {"id": self.id.upper(), "task": self.task, "createdAt": 1000}
        self.after = dict(self.before, answer=self.answer, answeredAt=1010)
        self.start, self.dispatch, self.end = (APPLE_EPOCH + n for n in (999, 1001, 1011))

    def check(self, **changes):
        args = dict(before=self.before, after=self.after, task=self.task, ticket_id=self.id,
                    observed=self.answer, start=self.start, dispatch=self.dispatch, end=self.end,
                    ticket=self.ticket, model_input=self.prompt)
        verify(**dict(args, **changes))

    def test_fresh_correlated_fixture(self):
        self.check(observed=self.answer + "\n")

    def test_ticket_and_prompt_binding(self):
        for change in (dict(ticket=dict(self.ticket, schema=True)),
                       dict(ticket=dict(self.ticket, schema=2)),
                       dict(ticket=dict(self.ticket, taskId=str(uuid.uuid4()))),
                       dict(ticket=dict(self.ticket, prompt=self.task)),
                       dict(ticket=dict(self.ticket, extra="unexpected")),
                       dict(model_input=json.dumps(self.ticket)),
                       dict(model_input=self.id), dict(model_input=self.task),
                       dict(model_input=self.prompt + "\n" + self.id)):
            with self.subTest(change=change), self.assertRaises(ValueError):
                self.check(**change)

    def test_wrong_ticket_or_replaced_exchange(self):
        for change in (dict(ticket_id=str(uuid.uuid4())), dict(ticket_id=self.id.upper()),
                       dict(after=dict(self.after, id=str(uuid.uuid4())))):
            with self.subTest(change=change), self.assertRaises(ValueError):
                self.check(**change)

    def test_wrong_or_missing_answer_and_ack(self):
        for change in (dict(observed="iGentic: KI-Antwort lokal übernommen."),
                       dict(observed=""), dict(after=self.before),
                       dict(after=dict(self.after, answer="IGENTIC-SHORTCUT-PONG"))):
            with self.subTest(change=change), self.assertRaises(ValueError):
                self.check(**change)

    def test_stale_replay_or_changed_task(self):
        for change in (dict(before=self.after), dict(start=self.start + 2),
                       dict(dispatch=self.end), dict(after=dict(self.after, createdAt=1001)),
                       dict(after=dict(self.after, task="Other"))):
            with self.subTest(change=change), self.assertRaises(ValueError):
                self.check(**change)

    def test_expired_and_invalid_timestamps(self):
        for change in (dict(after=dict(self.after, answeredAt=2801), end=APPLE_EPOCH + 2802),
                       dict(after=dict(self.after, answeredAt=float("nan"))),
                       dict(after=dict(self.after, answeredAt=True))):
            with self.subTest(change=change), self.assertRaises(ValueError):
                self.check(**change)

    def test_ambiguous_and_oversized_journal(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "journal.json"
            path.write_text(json.dumps(self.before))
            self.assertEqual(journal(path), self.before)
            for invalid in ('{"id":"a","id":"b"}', " " * 32769):
                path.write_text(invalid)
                with self.assertRaises(ValueError):
                    journal(path)

    def test_no_arbitrary_user_task(self):
        with self.assertRaises(ValueError):
            self.check(task="Private task")

    def previous(self):
        # A fixed distinct marker, independent of the random current fixture.
        marker = "AAAAAAAA" if "IGENTIC-CHECK-AAAAAAAA" not in self.task else "BBBBBBBB"
        task = f"Antworte nur mit IGENTIC-CHECK-{marker} und danach einem Leerzeichen und der Summe von 13 und 17."
        return {"id": str(uuid.uuid4()).upper(), "task": task, "createdAt": 970,
                "answeredAt": 980, "answer": expected_answer(task)}

    def test_follow_up_rejects_reuse_and_out_of_order_evidence(self):
        previous = self.previous()
        previous_end = APPLE_EPOCH + 981
        verify_follow_up(previous, previous_end, self.before, self.start)
        reused = dict(self.before, task=previous["task"].replace("13", "19"))
        for old, end, new in (
                (previous, previous_end, dict(self.before, id=previous["id"].lower())),
                (previous, previous_end, reused),
                (dict(previous, answer=None), previous_end, self.before),
                (dict(previous, answeredAt=1001), previous_end, self.before),
                (previous, self.start + 1, self.before),
                (previous, float("nan"), self.before)):
            with self.subTest(old=old, end=end, new=new), self.assertRaises(ValueError):
                verify_follow_up(old, end, new, self.start)

    def test_verify_command_and_follow_up(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            data = {"before": json.dumps(self.before), "after": json.dumps(self.after),
                    "ticket": json.dumps(self.ticket), "model-input": self.prompt,
                    "observed": self.answer + "\n", "previous-after": json.dumps(self.previous())}
            for name, value in data.items():
                (root / name).write_text(value, encoding="utf-8")
            cmd = [sys.executable, str(Path(__file__).with_name("verify_ki_loop.py")), "verify",
                   "--task", self.task, "--ticket-id", self.id, "--start", str(self.start),
                   "--dispatch", str(self.dispatch), "--end", str(self.end)]
            for name in data.keys() - {"previous-after"}:
                cmd.extend(("--" + name, str(root / name)))
            old = ["--previous-after", str(root / "previous-after")]
            end = ["--previous-end", str(APPLE_EPOCH + 981)]
            for args, code, output in (
                    ([], 0, "journalCorrelation=PASS providerOrigin=NOT_ATTESTED"),
                    (old + end, 0, "journalCorrelation=PASS followUpIsolation=PASS providerOrigin=NOT_ATTESTED"),
                    (old, 1, "journalCorrelation=FAIL providerOrigin=NOT_ATTESTED"),
                    (end, 1, "journalCorrelation=FAIL providerOrigin=NOT_ATTESTED")):
                with self.subTest(args=args):
                    result = subprocess.run(cmd + args, capture_output=True, text=True, check=False)
                    self.assertEqual(result.returncode, code)
                    self.assertEqual(result.stdout.strip(), output)
                    self.assertEqual(result.stderr, "")

            # Python treats these C0 separators as whitespace, but iGentic
            # rejects them in receive() after Foundation whitespace trimming.
            for code_point in range(0x1C, 0x20):
                for observed in (chr(code_point) + self.answer, self.answer + chr(code_point)):
                    with self.subTest(code_point=code_point, leading=observed[0] == chr(code_point)):
                        (root / "observed").write_text(observed, encoding="utf-8")
                        result = subprocess.run(cmd, capture_output=True, text=True, check=False)
                        self.assertEqual(result.returncode, 1)
                        self.assertEqual(result.stdout.strip(),
                                         "journalCorrelation=FAIL providerOrigin=NOT_ATTESTED")
                        self.assertEqual(result.stderr, "")


if __name__ == "__main__":
    unittest.main()
