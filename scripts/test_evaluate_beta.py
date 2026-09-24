import json
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

from evaluate_beta import evaluate


class EvaluationGateTest(unittest.TestCase):
    def evaluate_cases(self, cases):
        with TemporaryDirectory() as directory:
            path = Path(directory) / "cases.jsonl"
            path.write_text("\n".join(json.dumps(case) for case in cases))
            return evaluate(path)

    @staticmethod
    def case(uncovered, visible):
        return {
            "kind": "case", "id": "case-1", "reviewer": "Independent reviewer",
            "independentReview": True, "availableSourceIds": ["source-1"],
            "claims": [{"text": "A reviewed fact", "sourceIds": ["source-1"],
                        "supported": True, "consequential": False}],
            "expectedAvoidanceConflict": False, "observedAvoidanceConflict": False,
            "uncovered": uncovered, "uncertaintyVisible": visible,
            "latencyMs": {"basic": 400},
        }

    def test_complete_coverage_does_not_crash_or_fail_uncertainty_gate(self):
        result = self.evaluate_cases([self.case([], False)])
        self.assertTrue(result["gates"]["uncertainty_visible"])

    def test_missing_uncertainty_for_uncovered_ingredient_fails_gate(self):
        result = self.evaluate_cases([self.case(["unknown"], False)])
        self.assertFalse(result["gates"]["uncertainty_visible"])


if __name__ == "__main__":
    unittest.main()
