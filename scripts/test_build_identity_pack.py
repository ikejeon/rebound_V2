import json
import unittest
from pathlib import Path

from build_identity_pack import build, display, glossary_names, key

DATA = Path(__file__).resolve().parent.parent / "reviewed-data"
SEED = {
    "version": "old", "evidence": [], "formulas": [],
    "ingredients": [{"id": "water", "canonicalName": "Water", "aliases": ["Aqua"],
                     "identitySource": "https://example.test"}],
    "model": {"version": "m1", "normalizationVersion": "old", "status": "pending_review"},
}


def table(*rows):
    cells = "".join(f"<tr><td><p>{n}</p></td><td><p>{name}</p></td></tr>" for n, name in rows)
    return f"<table>{cells}</table>"


class IdentityPackTest(unittest.TestCase):
    def test_reads_numbered_entries_and_skips_overlong_names(self):
        html = table((1, "SODIUM\n PCA"), (2, "X" * 101), (3, "TEA-LACTATE"))
        self.assertEqual(glossary_names(html), ["SODIUM PCA", "TEA-LACTATE"])
        with self.assertRaises(SystemExit):
            glossary_names(table((1, "WATER"), (3, "RETINOL")))

    def test_display_keeps_acronyms(self):
        self.assertEqual(display("SODIUM PCA"), "Sodium PCA")
        self.assertEqual(display("TEA-LACTATE"), "TEA-Lactate")
        self.assertEqual(display("TEA TREE"), "Tea Tree")
        self.assertEqual(display("1,2-HEXANEDIOL"), "1,2-Hexanediol")

    def test_earlier_names_win_and_synonyms_must_agree(self):
        names = ["AQUA", "BENZOPHENONE-3"]
        synonyms = [{"name": "BENZOPHENONE-3", "aliases": ["Oxybenzone"], "source": "https://b"}]
        pack = build(names, SEED, synonyms, "new", "m2")
        self.assertEqual([i["id"] for i in pack["ingredients"]], ["water", "benzophenone-3"])
        self.assertEqual(pack["ingredients"][1]["aliases"], ["Oxybenzone"])
        self.assertEqual(pack["model"]["normalizationVersion"], "new")
        self.assertEqual(SEED["version"], "old")
        with self.assertRaises(SystemExit):
            build(names, SEED, [{"name": "Water", "aliases": ["Benzophenone-3"], "source": "x"},
                                *synonyms], "new", "m2")
        with self.assertRaises(SystemExit):
            build(names, SEED, [{"name": "Unknown", "aliases": [], "source": "x"}], "new", "m2")

    def test_published_pack_has_one_owner_per_name(self):
        pack = json.loads((DATA / "identity-2026-12-22.json").read_text(encoding="utf-8"))
        owner = {}
        for item in pack["ingredients"]:
            for name in {item["id"], item["canonicalName"], *item["aliases"]}:
                self.assertEqual(owner.setdefault(key(name), item["id"]), item["id"])
        for group in json.loads((DATA / "label-names.json").read_text(encoding="utf-8")):
            for alias in group["aliases"]:
                self.assertEqual(owner[key(alias)], owner[key(group["name"])])


if __name__ == "__main__":
    unittest.main()
