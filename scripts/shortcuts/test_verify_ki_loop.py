import json
import tempfile
import unittest
import uuid
from pathlib import Path

from verify_ki_loop import APPLE_EPOCH, expected_answer, expected_prompt, journal, new_task, verify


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


if __name__ == "__main__":
    unittest.main()
