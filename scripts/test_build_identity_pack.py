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
        self.assertEqual(display("TEA C12-13 ALKYL SULFATE"), "TEA C12-13 Alkyl Sulfate")
        self.assertEqual(display("1,2-HEXANEDIOL"), "1,2-Hexanediol")
        self.assertEqual(display("CERAMIDE EOP"), "Ceramide EOP")
        self.assertEqual(display("CERAMIDE 6 II"), "Ceramide 6 II")
        self.assertEqual(display("GLYCERYL STEARATE SE"), "Glyceryl Stearate SE")
        self.assertEqual(display("SD ALCOHOL 40-B"), "SD Alcohol 40-B")
        self.assertEqual(display("SH-OLIGOPEPTIDE-1"), "sh-Oligopeptide-1")
        self.assertEqual(display("CHLORELLA SP. EXTRACT"), "Chlorella Sp. Extract")

    def test_earlier_names_win_and_synonyms_must_agree(self):
        names = ["AQUA", "BENZOPHENONE-3"]
        synonyms = [{"name": "BENZOPHENONE-3", "aliases": ["Oxybenzone"], "source": "https://b"}]
        pack = build(names, SEED, [], synonyms, "new", "m2")
        self.assertEqual([i["id"] for i in pack["ingredients"]], ["water", "benzophenone-3"])
        self.assertEqual(pack["ingredients"][1]["aliases"], ["Oxybenzone"])
        self.assertEqual(pack["model"]["normalizationVersion"], "new")
        self.assertEqual(SEED["version"], "old")
        with self.assertRaises(SystemExit):
            build(names, SEED, [], [{"name": "Water", "aliases": ["Benzophenone-3"], "source": "x"},
                                *synonyms], "new", "m2")
        with self.assertRaises(SystemExit):
            build(names, SEED, [], [{"name": "Unknown", "aliases": [], "source": "x"}], "new", "m2")

    def test_names_of_one_substance_become_one_ingredient(self):
        names = ["COLOPHONIUM", "RETINOL", "ROSIN"]
        rosin = {"name": "ROSIN", "aliases": ["Colophonium", "Colophony"], "source": "https://r"}
        pack = build(names, SEED, [], [rosin], "new", "m2")
        self.assertEqual([i["id"] for i in pack["ingredients"]], ["water", "rosin", "retinol"])
        self.assertEqual(pack["ingredients"][1]["aliases"], ["Colophonium", "Colophony"])

    def test_a_name_outside_the_glossary_must_be_marked(self):
        red = {"name": "D&C Red No. 7", "aliases": ["Red 7"], "source": "x", "addition": True}
        pack = build(["AQUA"], SEED, [], [red], "new", "m2")
        self.assertEqual(pack["ingredients"][1]["canonicalName"], "D&C Red No. 7")
        with self.assertRaises(SystemExit):
            build(["D&C RED NO. 7"], SEED, [], [red], "new", "m2")

    def test_published_pack_has_one_owner_per_name(self):
        pack = json.loads((DATA / "identity-2026-12-25.json").read_text(encoding="utf-8"))
        owner = {}
        for item in pack["ingredients"]:
            for name in {item["id"], item["canonicalName"], *item["aliases"]}:
                self.assertEqual(owner.setdefault(key(name), item["id"]), item["id"])
        for group in json.loads((DATA / "label-names.json").read_text(encoding="utf-8")):
            for alias in group["aliases"]:
                self.assertEqual(owner[key(alias)], owner[key(group["name"])])


if __name__ == "__main__":
    unittest.main()
