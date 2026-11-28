import unittest
from unittest.mock import patch

from tiny_decision_challenge import CASES, evaluate_challenge


class TinyDecisionChallengeTests(unittest.TestCase):
    def test_baseline_accounting(self):
        result = evaluate_challenge()
        self.assertEqual(result["totals"]["cases"], 36)
        self.assertEqual(result["totals"]["correct"], 16)
        self.assertEqual(result["totals"]["wrong_nonclarify"], 3)
        self.assertEqual(result["totals"]["out_of_scope_cases"], 4)
        self.assertEqual(result["totals"]["out_of_scope_wrong"], 2)
        self.assertEqual(result["languages"]["de"]["correct"], 9)
        self.assertEqual(result["languages"]["en"]["correct"], 7)
        self.assertEqual(sum(result["confusion"].values()), 36)

    def test_reproducible(self):
        self.assertEqual(evaluate_challenge(), evaluate_challenge())

    def test_fixture_mutation_rejected(self):
        with patch.dict(CASES, {"de": {"clarify": ["changed"]}}):
            with self.assertRaisesRegex(ValueError, "frozen challenge changed"):
                evaluate_challenge()

    def test_training_overlap_rejected(self):
        with patch.dict("tiny_decision_challenge.TRAIN", {"clarify": [CASES["de"]["clarify"][0]]}):
            with self.assertRaisesRegex(ValueError, "overlaps"):
                evaluate_challenge()


if __name__ == "__main__":
    unittest.main()
