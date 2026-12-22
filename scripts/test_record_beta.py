from contextlib import redirect_stdout
from datetime import datetime, timedelta, timezone
from http.server import BaseHTTPRequestHandler, HTTPServer
import io
import json
from pathlib import Path
from tempfile import TemporaryDirectory
from threading import Thread
import unittest
from unittest.mock import patch

from evaluate_beta import evaluate
from record_beta import main

CASE = {
    "expectedAvoidanceConflict": True,
    "assessment": {
        "formula": {"ingredientsText": "Water, Mystery", "category": "serum",
                    "useType": "leave_on", "confirmed": True, "market": "US"},
        "profile": {"skinType": "dry", "avoidIngredients": ["Water"], "observations": []},
        "goals": ["hydration"],
    },
}


class FakeRebound(BaseHTTPRequestHandler):
    """Answers with the API's response shapes; each test sets `explanations` and `key`."""

    explanations = []
    key = None

    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        if self.key and self.headers["Authorization"] != f"Bearer {self.key}":
            return self.reply(401, {"message": "Beta access key required"})
        if self.path.endswith("/formulas/resolve"):
            if body["ingredientsText"].count("(") != body["ingredientsText"].count(")"):
                return self.reply(400, {"message": "Unbalanced parentheses in ingredient label"})
            names = [name.strip() for name in body["ingredientsText"].split(",")]
            return self.reply(200, {"ingredients": [{"raw": name} for name in names]})
        if self.path.endswith("/assessments"):
            return self.reply(200, {"findings": [{"kind": "avoidance_conflict"}]})
        response = self.explanations.pop(0)
        if response is None:
            return self.reply(429, {"message": "Quota reached"}, {"Retry-After": "60"})
        return self.reply(200, response)

    def reply(self, status, body, headers=None):
        self.send_response(status)
        for name, value in (headers or {}).items():
            self.send_header(name, value)
        self.end_headers()
        self.wfile.write(json.dumps(body).encode())

    def log_message(self, *arguments):
        pass


def explanation(fetched=timedelta(0), **changes):
    """An explanation whose source was fetched `fetched` before the response."""
    now = datetime.now(timezone.utc)
    return {
        "status": "partial", "explanationId": "explanation-1", "knowledgeRevision": "revision-1",
        "summary": "Water is a solvent.", "summarySourceIds": ["source-1"],
        "claims": [{"text": "Water dissolves.", "ingredient": "Water", "sourceIds": ["source-1"]}],
        "conflicts": [], "uncovered": ["Mystery"], "reason": None, "generatedAt": now.isoformat(),
        "sources": [{"id": "source-1", "title": "Water", "url": "https://example.org/water",
                     "excerpt": "Water is a solvent.", "retrievedAt": (now - fetched).isoformat()}],
    } | changes


class RecordBetaTest(unittest.TestCase):
    def setUp(self):
        temporary = TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.directory = Path(temporary.name)
        self.ledger = self.directory / "private-beta.jsonl"
        FakeRebound.explanations, FakeRebound.key = [], None
        server = HTTPServer(("127.0.0.1", 0), FakeRebound)
        self.url = f"http://127.0.0.1:{server.server_port}/api/v1"
        Thread(target=server.serve_forever, args=(0.01,), daemon=True).start()
        self.addCleanup(server.server_close)
        self.addCleanup(server.shutdown)

    def file(self, name, content):
        path = self.directory / name
        path.write_text(content)
        return str(path)

    def record(self, *arguments, answers=()):
        """Run the tool with scripted answers; an exhausted script acts like Ctrl-D."""
        with (patch("builtins.input", side_effect=[*answers, EOFError]),
              patch.dict("os.environ", {"REBOUND_BETA_KEY": "secret-key"}),
              redirect_stdout(io.StringIO()) as output):
            result = main(["--api", self.url, "--eval-dir", str(self.directory), *arguments])
        self.output = output.getvalue()
        return result

    def records(self):
        return [json.loads(line) for line in self.ledger.read_text().splitlines()]

    def photo(self, *arguments, image="label.JPG", content="pixels", ocr="Water, Glycerln"):
        return self.record("photo", self.file(image, content), "--label", "label-1", "--consented",
                           *(arguments or (
                               "--readable", "--truth", self.file("t", "Water, Glycerin"),
                               "--ocr", self.file("o", ocr))))

    def run_case(self, *explanations, warm=False):
        FakeRebound.explanations = list(explanations)
        result = self.record("run", self.file("case.json", json.dumps(CASE)),
                             *(["--warm"] if warm else []))
        sheets = list((self.directory / "private").glob("*.json"))
        return result, sheets[0] if sheets else None

    def latency(self, *explanations, warm=False):
        result, sheet = self.run_case(*explanations, warm=warm)
        self.assertEqual(0, result)
        return set(json.loads(sheet.read_text())["record"]["latencyMs"])

    def test_photo_keeps_ocr_mistakes_and_a_local_copy(self):
        self.assertEqual(0, self.photo())
        photo, = self.records()
        self.assertEqual(["Water", "Glycerin"], photo["truthTokens"])
        self.assertEqual(["Water", "Glycerln"], photo["ocrTokens"])
        self.assertEqual("pixels", (self.directory / "photos" / f"{photo['id']}.jpg").read_text())
        self.assertEqual(0.5, evaluate(self.ledger)["ocrRecall"])

    def test_same_photo_cannot_be_counted_twice(self):
        self.photo()
        self.assertIn("already in", self.photo(image="renamed.jpg"))
        self.assertEqual(1, len(self.records()))

    def test_ocr_text_the_app_cannot_split_counts_as_nothing_recognized(self):
        self.assertEqual(0, self.photo(ocr="Water, Glycerin (vegetable"))
        self.assertEqual([], self.records()[0]["ocrTokens"])
        self.assertIn("Unbalanced parentheses", self.output)

    def test_unreadable_photo_needs_no_ingredients(self):
        self.assertEqual(0, self.photo("--unreadable"))
        self.assertFalse(self.records()[0]["readable"])

    def test_photo_without_consent_is_refused(self):
        with patch("sys.stderr", io.StringIO()), self.assertRaises(SystemExit):
            self.record("photo", self.file("a.jpg", "x"), "--label", "label-1", "--unreadable")
        self.assertFalse(self.ledger.exists())

    def test_beta_key_is_sent_and_a_rejected_key_records_nothing(self):
        FakeRebound.key = "secret-key"
        self.assertEqual(0, self.photo())
        FakeRebound.key = "another-key"
        self.assertIn("REBOUND_BETA_KEY", self.photo(content="other pixels"))
        self.assertEqual(1, len(self.records()))

    def test_run_leaves_every_judgment_empty_and_records_nothing_yet(self):
        result, sheet = self.run_case(explanation())
        self.assertEqual(0, result)
        self.assertFalse(self.ledger.exists())
        record = json.loads(sheet.read_text())["record"]
        self.assertTrue(record["observedAvoidanceConflict"])
        self.assertEqual(["Water is a solvent.", "Water dissolves."],
                         [claim["text"] for claim in record["claims"]])
        judgments = [record["reviewer"], record["independentReview"], record["uncertaintyVisible"],
                     *(claim[field] for claim in record["claims"]
                       for field in ("supported", "consequential"))]
        self.assertEqual({None}, set(judgments))

    def test_only_a_call_that_fetched_sources_counts_as_cold(self):
        self.assertEqual({"basic", "cold"}, self.latency(explanation()))

    def test_first_call_that_reused_sources_has_no_cold_time(self):
        self.assertEqual({"basic"}, self.latency(explanation(timedelta(hours=1))))

    def test_repeat_call_on_the_same_research_counts_as_warm(self):
        self.assertEqual({"basic", "cold", "warm"},
                         self.latency(explanation(), explanation(timedelta(minutes=1)), warm=True))

    def test_repeat_call_on_other_or_stale_research_is_not_warm(self):
        for changes in ({"knowledgeRevision": "revision-2"}, {"reason": "stale_sources"}):
            with self.subTest(changes):
                for sheet in (self.directory / "private").glob("*.json"):
                    sheet.unlink()
                self.assertEqual({"basic", "cold"}, self.latency(
                    explanation(), explanation(**changes), warm=True))

    def test_failed_repeat_call_keeps_the_first_result(self):
        self.assertEqual({"basic", "cold"}, self.latency(explanation(), None, warm=True))
        self.assertIn("Retry after 60 seconds", self.output)

    def test_unavailable_explanation_is_not_a_case(self):
        result, sheet = self.run_case(explanation(status="unavailable", summary="AI is off"))
        self.assertIn("AI is off", result)
        self.assertIsNone(sheet)

    def test_missing_evidence_has_no_claims_to_review(self):
        _, sheet = self.run_case(explanation(
            explanationId=None, reason="no_evidence", summary="No usable trusted sources.",
            summarySourceIds=[], claims=[], sources=[]))
        self.assertEqual([], json.loads(sheet.read_text())["record"]["claims"])
        self.assertEqual(0, self.record("review", str(sheet), answers=["AB", "y", "y"]))

    def test_review_resumes_after_an_interruption_and_passes_the_checker(self):
        _, sheet = self.run_case(explanation())
        stopped = self.record("review", str(sheet), answers=["AB", "y", "y", "n"])
        self.assertIn("run the same command", stopped)
        self.assertFalse(self.ledger.exists())
        self.assertEqual(0, self.record("review", str(sheet), answers=["maybe", "n", "y", "y"]))
        case, = self.records()
        self.assertEqual([(True, False), (False, True)],
                         [(c["supported"], c["consequential"]) for c in case["claims"]])
        result = evaluate(self.ledger)
        self.assertEqual(1, result["unsupportedConsequentialClaims"])
        self.assertTrue(result["gates"]["no_missed_seeded_conflicts"])
        self.assertTrue(result["gates"]["uncertainty_visible"])
        self.assertIn("already in", self.record("review", str(sheet)))

    def test_reviewer_who_is_not_independent_is_refused(self):
        _, sheet = self.run_case(explanation())
        self.assertIn("independent", self.record("review", str(sheet), answers=["AB", "n"]))
        self.assertFalse(self.ledger.exists())
        self.assertIsNone(json.loads(sheet.read_text())["record"]["reviewer"])


if __name__ == "__main__":
    unittest.main()
