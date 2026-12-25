"""Checks the store listing (docs/STORE.md) and the texts in the store pictures."""

import json
import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
LISTING = (ROOT / "docs/STORE.md").read_text().split("\n## ")[1]
PICTURES = (ROOT / "mobile/store/screenshots_test.dart").read_text()
ANSWERS = json.loads((ROOT / "mobile/store/answers.json").read_text())
# A cosmetic may not be sold with these, and a source rarely says them of one ingredient.
PROMISES = re.compile(
    r"\b(safe\w*|gentle|compatib\w+|tolera\w+|adverse|irritat\w+|allerg\w+|hypoallergenic"
    r"|treat\w*|heal\w*|cure\w*|medic\w+|dermatolog\w+|keratolytic|agent|proven?|shown)\b",
    re.IGNORECASE,
)


class StoreTest(unittest.TestCase):
    def test_texts_fit_their_fields(self):
        limits = re.findall(r"^\| [^|(]+\([^|)]*?(\d+)\) \| (.+) \|$", LISTING, re.MULTILINE)
        self.assertEqual(["30", "30", "80", "100"], [limit for limit, _ in limits])
        for limit, text in limits:
            self.assertLessEqual(len(text.encode()), int(limit), text)

    def test_the_listing_says_that_photos_are_misread(self):
        self.assertIn("misread", LISTING)
        self.assertNotRegex(LISTING, r"(?i)\bat once\b|\binstant")
        # A misread name is not found, so no headline may say that the app finds them all.
        headlines = re.findall(r"tagline: '(.+)'", PICTURES)
        self.assertEqual(5, len(headlines))
        for headline in headlines:
            self.assertNotRegex(headline, r"(?i)\bfinds?\b|\btells?\b")

    def test_the_pictured_explanation_promises_nothing(self):
        explanation = ANSWERS["explanation"]
        claims = explanation["claims"]
        for text in [explanation["summary"], *(claim["text"] for claim in claims)]:
            self.assertNotRegex(text, PROMISES)

    def test_the_pictured_explanation_belongs_to_its_label(self):
        explanation = ANSWERS["explanation"]
        label = ANSWERS["results"]["explained"]["formula"]["rawText"].split(", ")
        sources = {source["id"] for source in explanation["sources"]}
        self.assertLessEqual(set(explanation["summarySourceIds"]), sources)
        for claim in explanation["claims"]:
            self.assertIn(claim["ingredient"], label)
            self.assertIn(claim["ingredient"].lower(), claim["text"].lower())
            self.assertLessEqual(set(claim["sourceIds"]), sources)
        # The app lists every other ingredient as not explained.
        explained = {claim["ingredient"] for claim in explanation["claims"]}
        self.assertEqual(set(label) - {"Water"}, explained | set(explanation["uncovered"]))


if __name__ == "__main__":
    unittest.main()
