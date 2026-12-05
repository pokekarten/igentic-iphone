import unittest
import uuid

from verify_ki_loop import APPLE_EPOCH
from verify_system_ki_journal import ANSWER, TASK, verify


class SystemJournalTests(unittest.TestCase):
    def setUp(self):
        self.id = str(uuid.uuid4())
        self.log = "IGENTIC_SYSTEM_KI_TASK_ID=" + self.id
        self.state = {"id": self.id.upper(), "task": TASK, "answer": ANSWER,
                      "createdAt": 100, "answeredAt": 110}
        self.start, self.end = APPLE_EPOCH + 99, APPLE_EPOCH + 111

    def test_exact_fresh_reply(self):
        verify(self.state, self.log, self.start, self.end)

    def test_reject_missing_ambiguous_or_wrong_id(self):
        for log in ("", self.log + "\nIGENTIC_SYSTEM_KI_TASK_ID=" + str(uuid.uuid4()),
                    "IGENTIC_SYSTEM_KI_TASK_ID=" + str(uuid.uuid4())):
            with self.subTest(log=log), self.assertRaises(ValueError):
                verify(self.state, log, self.start, self.end)

    def test_reject_modified_reply_or_stale_task(self):
        for changes in ({"answer": "Replay fixture"}, {"task": "Other"},
                        {"createdAt": 98}, {"answeredAt": 112}, {"answeredAt": None},
                        {"answeredAt": float("nan")}, {"id": str(uuid.uuid4())}):
            with self.subTest(changes=changes), self.assertRaises(ValueError):
                verify(dict(self.state, **changes), self.log, self.start, self.end)

    def test_expired_reply(self):
        with self.assertRaises(ValueError):
            verify(dict(self.state, answeredAt=1901), self.log, self.start, APPLE_EPOCH + 1902)
