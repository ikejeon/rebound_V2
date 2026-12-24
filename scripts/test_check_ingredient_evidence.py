import copy
import json
import unittest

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


if __name__ == "__main__":
    unittest.main()
