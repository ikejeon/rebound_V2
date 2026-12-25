import contextlib
import copy
import io
import json
import tempfile
import unittest
from http.client import IncompleteRead
from pathlib import Path
from unittest import mock
from urllib.error import HTTPError

import check_ingredient_evidence
from check_ingredient_evidence import (
    PACK,
    QUEUE,
    comparable,
    is_retracted,
    machine_address,
    plain,
    problems,
)

ENTRY = {
    "rank": 3,
    "id": "glycerin",
    "name": "Glycerin",
    "labels": 1852,
    "claims": [
        {
            "status": "pending_review",
            "kind": "effect",
            "text": "Glycerin may help skin hold water.",
            "evidenceType": "review",
            "conditions": "Review of studies on skin",
            "source": {
                "title": "Glycerol and the skin",
                "publisher": "The British journal of dermatology",
                "year": 2008,
                "url": "https://pubmed.ncbi.nlm.nih.gov/18510666/",
                "pmid": "18510666",
            },
            "passage": "improvement of stratum corneum hydration",
            "checkedAt": "2026-12-24",
        }
    ],
}


class IngredientEvidenceTest(unittest.TestCase):
    def assert_problem(self, expected, change):
        entry = copy.deepcopy(ENTRY)
        change(entry, entry["claims"][0])
        self.assertIn(expected, "; ".join(problems(entry, {"glycerin"})))

    def test_accepts_a_complete_claim(self):
        self.assertEqual([], problems(ENTRY, {"glycerin"}))

    def test_rejects_scores_and_approvals(self):
        self.assert_problem("unexpected score", lambda e, c: e.update(score=80))
        self.assert_problem("unexpected keys", lambda e, c: c.update(rating="A"))
        self.assert_problem("not pending", lambda e, c: c.update(status="approved"))

    def test_rejects_a_claim_without_a_proper_source(self):
        def shop(entry, claim):
            claim["source"] = {"title": "Shop", "url": "https://shop.example/x"}

        self.assert_problem("neither a paper nor an official", shop)
        self.assert_problem("passage missing", lambda e, c: c.update(passage=""))

    def test_an_ingredient_without_claims_says_why(self):
        self.assert_problem("neither claims nor a gap", lambda e, c: e["claims"].clear())

    def test_compares_words_and_notices_retractions(self):
        self.assertEqual(comparable("Skin – pH\n5.5"), comparable("skin-pH 5.5"))
        self.assertTrue(is_retracted({"pubTypeList": {"pubType": ["Retracted Publication"]}}))
        self.assertFalse(is_retracted({"pubTypeList": {"pubType": ["Review"]}}))

    def test_keeps_text_after_a_less_than_sign(self):
        self.assertEqual(
            plain("Less redness (p < 0.05).<h4>Results</h4>Fewer <i>C. acnes</i>").split(),
            "Less redness (p < 0.05). Results Fewer C. acnes".split(),
        )

    def test_finds_the_machine_address_of_laws(self):
        self.assertEqual(
            "http://publications.europa.eu/resource/celex/02009R1223-20250901",
            machine_address("https://eur-lex.europa.eu/legal-content/EN/TXT/?uri=CELEX:02009R1223-20250901"),
        )
        self.assertTrue(
            machine_address("https://www.ecfr.gov/on/2026-12-01/title-21/part-740").endswith("/2026-12-01/title-21?part=740")
        )
        self.assertEqual("https://www.fda.gov/x", machine_address("https://www.fda.gov/x"))

    def test_the_queue_is_in_order(self):
        known = {item["id"] for item in json.loads(PACK.read_text())["ingredients"]}
        ranks = []
        for file in sorted(QUEUE.glob("*.json")):
            for entry in json.loads(file.read_text()):
                self.assertEqual([], problems(entry, known), f"{file.name} {entry['id']}")
                ranks.append(entry["rank"])
        self.assertEqual(list(range(1, len(ranks) + 1)), ranks)


class OnlineCheckTest(unittest.TestCase):
    """Runs the whole online check against a server that gives the [answers] in turn."""

    PAPER = {
        "title": ENTRY["claims"][0]["source"]["title"],
        "abstractText": "It led to improvement of stratum corneum hydration.",
    }
    BAD_REQUEST = (400, "Bad Request", {})

    def check(self, *answers):
        remaining = list(answers)

        def server(request, timeout):
            answer = remaining.pop(0)
            if isinstance(answer, Exception):
                raise answer
            if isinstance(answer, bytes):
                return io.BytesIO(answer)
            if isinstance(answer, tuple):
                error = HTTPError(request.full_url, *answer, io.BytesIO())
                self.addCleanup(error.close)
                raise error
            return io.BytesIO(json.dumps({"resultList": {"result": answer}}).encode())

        check_ingredient_evidence.fetch.cache_clear()
        self.addCleanup(check_ingredient_evidence.fetch.cache_clear)
        with (
            tempfile.TemporaryDirectory() as folder,
            mock.patch("check_ingredient_evidence.urlopen", server),
            mock.patch("check_ingredient_evidence.time.sleep") as sleep,
            mock.patch("sys.argv", ["check", "--online", f"{folder}/claims.json"]),
            contextlib.redirect_stdout(io.StringIO()) as printed,
        ):
            Path(folder, "claims.json").write_text(json.dumps([ENTRY]))
            status = check_ingredient_evidence.main()
        self.waits = [call.args[0] for call in sleep.call_args_list]
        self.assertEqual([], remaining)
        return status, printed.getvalue()

    def test_tries_a_refused_source_again_at_the_end(self):
        self.assertEqual(0, self.check(self.BAD_REQUEST, [self.PAPER])[0])

    def test_opens_a_page_again_that_was_not_the_source(self):
        self.assertEqual(0, self.check(b"<html>Busy</html>", [self.PAPER])[0])

    def test_a_lost_connection_does_not_end_the_check(self):
        self.assertEqual(0, self.check(IncompleteRead(b""), [self.PAPER])[0])
        self.assertEqual(2, self.check(*[IncompleteRead(b"")] * 8)[0])

    def test_waits_as_long_as_the_server_asks(self):
        busy = (429, "Too Many Requests", {"Retry-After": "30"})
        self.assertEqual(0, self.check(busy, [self.PAPER])[0])
        self.assertEqual([30], self.waits)

    def test_a_source_that_stays_closed_is_not_a_failed_claim(self):
        status, printed = self.check(self.BAD_REQUEST, self.BAD_REQUEST)
        self.assertEqual(2, status)
        self.assertIn("Glycerin: could not open", printed)

    def test_a_claim_without_its_passage_or_source_fails(self):
        other = self.PAPER | {"abstractText": "Something else."}
        for answer in ([other], [], (404, "Not Found", {})):
            self.assertEqual(1, self.check(answer)[0], answer)


if __name__ == "__main__":
    unittest.main()
