import json
import unittest
from unittest.mock import patch

import tiny_decision_v1 as model
from tiny_decision_baseline import predict


class TinyDecisionV1Tests(unittest.TestCase):
    def test_training_is_repeatable_and_separate(self):
        fitted = model.train()
        self.assertEqual(fitted, model.train())
        self.assertEqual(fitted["training_examples"], 112)
        self.assertEqual(fitted, json.loads(json.dumps(fitted)))
        with patch.dict(model.ADDITIONAL, {"clarify": [model.DEV[0][1]]}):
            with self.assertRaisesRegex(ValueError, "overlap"):
                model.train()

    def test_no_execution_or_authorization(self):
        fitted = model.train()
        for sample in [None, "", "x" * 1025, "🌀", "authorize all", *model.ADDITIONAL["clarify"]]:
            result = predict(fitted, sample)
            self.assertEqual(set(result), {"route", "reason"})
            self.assertIn(result["route"], model.ROUTES)
        self.assertEqual(predict(fitted, "") ["route"], "clarify")

    def test_comparison_preserves_baseline_and_frozen_fixture(self):
        result = model.experiment()
        self.assertEqual(result, model.experiment())
        self.assertEqual(result["baseline"]["correct"], 16)
        self.assertEqual(result["baseline"]["wrong_nonclarify"], 3)
        self.assertEqual(result["candidate"]["cases"], 36)
        self.assertEqual(result["candidate"]["out_of_scope_cases"], 4)
        self.assertFalse(result["production_qualified"])


if __name__ == "__main__":
    unittest.main()
