#!/usr/bin/env python3
"""Asks a running API about invented products and writes answers.json.

Usage: answers.py http://127.0.0.1:8080/api/v1

The AI explanation is kept, because it costs money and comes out differently
every time. It fits exactly the label of the cream. DeepSeek wrote its sentences
in the tests, and those were chosen that hold up against their sources. Check
a new one the same way before it goes into a store picture.
"""

import json
import sys
from pathlib import Path
from urllib.parse import quote
from urllib.request import Request, urlopen

FILE = Path(__file__).with_name("answers.json")
# Every result needs the same profile, or the comparison says that it changed.
PROFILE = {
    "skinType": "combination",
    "avoidIngredients": ["Fragrance", "Parabens", "Sulfates"],
    "observations": [],
}
GOALS = ["hydration"]
TYPED = "retin"
PRODUCTS = {
    "avoided": (
        "Evening Serum",
        "serum",
        "Water, Glycerin, Niacinamide, Butylene Glycol, Squalane, Panthenol, "
        "Tocopherol, Xanthan Gum, Phenoxyethanol, Parfum",
    ),
    "clear": (
        "Daily Niacinamide Serum",
        "serum",
        "Aqua, Glycerin, Niacinamide, Zinc PCA, Panthenol, Sodium Hyaluronate, "
        "Xanthan Gum, Phenoxyethanol, Chlorphenesin",
    ),
    "explained": (
        "Soft Comfort Cream",
        "moisturizer",
        "Water, Glycerin, Urea, Beeswax",
    ),
}


def main() -> None:
    api = sys.argv[1]

    def ask(path: str, body: dict | None = None) -> object:
        data = json.dumps(body).encode() if body else None
        request = Request(api + path, data, {"Content-Type": "application/json"})
        with urlopen(request, timeout=30) as response:
            return json.load(response)

    results = {}
    for key, (name, category, label) in PRODUCTS.items():
        formula = {
            "labelName": name,
            "ingredientsText": label,
            "category": category,
            "useType": "leave_on",
            "confirmed": True,
            "market": "US",
        }
        body = {"formula": formula, "profile": PROFILE, "goals": GOALS}
        results[key] = ask("/assessments", body)
    answers = {
        "profile": PROFILE | {"goals": GOALS},
        "results": results,
        "typed": TYPED,
        "suggestions": ask("/ingredients?query=" + quote(TYPED)),
        "explanation": json.loads(FILE.read_text())["explanation"],
    }
    FILE.write_text(json.dumps(answers, indent=1, ensure_ascii=False) + "\n")


if __name__ == "__main__":
    main()
