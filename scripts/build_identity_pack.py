#!/usr/bin/env python3
"""Build an ingredient-name pack from the EU glossary, confirmed synonyms and an earlier pack.

The glossary is Commission Implementing Decision (EU) 2022/677. Download it once:

    curl -L -H 'Accept: application/xhtml+xml' -H 'Accept-Language: eng' \\
      -o glossary.xhtml http://publications.europa.eu/resource/celex/32022D0677
    python3 scripts/build_identity_pack.py glossary.xhtml --version identity-2026-12-25 \\
      --model pending-review-v4 --output reviewed-data/identity-2026-12-25.json

The output depends only on the inputs, so a published pack can be rebuilt and compared.
"""
import argparse
import json
import re
import unicodedata
from html.parser import HTMLParser
from pathlib import Path

GLOSSARY = "http://data.europa.eu/eli/dec_impl/2022/677/oj"
DATA = Path(__file__).resolve().parent.parent / "reviewed-data"
MAX_NAME = 100  # An avoided ingredient can be at most this long.
ACRONYMS = {
    "AHA", "AMP", "AMPD", "ATP", "BHA", "CI", "DEA", "DNA", "EDTA", "HDI", "HEA", "HEMA", "IPDI",
    "MA", "MDI", "MEA", "MEK", "MIPA", "NTA", "PABA", "PCA", "PEG", "PEI", "PNA", "RNA", "SE",
    "SMDI", "TDI", "TEA", "TIPA", "VA",
}


def key(name):
    """The same comparison form as Normalizer.key in the backend."""
    return re.sub(r"\s+", " ", unicodedata.normalize("NFKC", name).lower().strip())


class Rows(HTMLParser):
    def __init__(self):
        super().__init__()
        self.rows, self.row, self.cell = [], None, None

    def handle_starttag(self, tag, attrs):
        if tag == "tr":
            self.row = []
        elif tag == "td" and self.row is not None:
            self.cell = []

    def handle_data(self, data):
        if self.cell is not None:
            self.cell.append(data)

    def handle_endtag(self, tag):
        if tag == "td" and self.cell is not None:
            self.row.append(re.sub(r"\s+", " ", "".join(self.cell)).strip())
            self.cell = None
        elif tag == "tr" and self.row is not None:
            self.rows.append(self.row)
            self.row = None


def glossary_names(html):
    parser = Rows()
    parser.feed(html)
    entries = [row for row in parser.rows if len(row) == 2 and row[0].isdigit()]
    if [int(number) for number, _ in entries] != list(range(1, len(entries) + 1)):
        raise SystemExit("The glossary entries are not numbered in order; check the download")
    return [name for _, name in entries if name and len(name) <= MAX_NAME]


def display(name):
    """SODIUM PCA becomes Sodium PCA; a word without vowels is taken as an abbreviation."""
    def word(match):
        text = match.group()
        code = re.fullmatch(r"[^AEIOUY\W\d_]+", text) and text not in {"RD", "RG", "SP", "ST"}
        return text if code or text in ACRONYMS or len(text) == 1 else text.capitalize()

    shown = re.sub(r"[^\W\d_]+(?:'S\b)?", word, name)
    # "Tea" is a plant, except in a chemical name such as TEA-LACTATE or TEA C12-13 ALKYL SULFATE.
    shown = re.sub(r"\bTEA\b(?!-| C\d)", "Tea", shown)
    # The kind of ceramide is a code, as in Ceramide EOP or Ceramide 6 II.
    shown = re.sub(r"\bCeramide (?:\d )?[A-Z][a-z]{1,2}\b",
                   lambda match: "Ceramide" + match.group()[8:].upper(), shown)
    # Prefixes for how a peptide was made are written in lower case.
    return re.sub(r"\b(?:RH|SH|SR)-", lambda match: match.group().lower(), shown)


def build(names, seed, formulas, synonyms, version, model):
    ingredients = {item["id"]: {**item, "aliases": list(item["aliases"])}
                   for item in seed["ingredients"]}
    owner = {}
    for item in ingredients.values():
        for name in (item["id"], item["canonicalName"], *item["aliases"]):
            owner[key(name)] = item["id"]

    def add(name, source):
        if key(name) not in owner:
            owner[key(name)] = key(name)
            ingredients[key(name)] = {"id": key(name), "canonicalName": display(name),
                                      "aliases": [], "identitySource": source}
        return ingredients[owner[key(name)]]

    known = {key(name): name for name in names}
    grouped = set()
    for group in synonyms:
        # "addition" marks a name that only US labels use, such as D&C Red No. 7.
        listed = key(group["name"]) in owner or key(group["name"]) in known
        if listed == group.get("addition", False):
            raise SystemExit(f"{group['name']} is " + (
                "already listed" if listed else "in neither the glossary nor the earlier pack"))
        item = add(known.get(key(group["name"]), group["name"]), group["source"])
        if item["id"] in grouped:
            raise SystemExit(f"Two synonym groups both name {item['canonicalName']}")
        grouped.add(item["id"])
        for alias in group["aliases"]:
            if owner.setdefault(key(alias), item["id"]) != item["id"]:
                raise SystemExit(f"{alias} already names {owner[key(alias)]}")
            item["aliases"].append(alias)
    for name in names:
        add(name, GLOSSARY)

    return {**seed, "version": version, "ingredients": list(ingredients.values()),
            "formulas": formulas,
            "model": {**seed["model"], "version": model, "normalizationVersion": version}}


def write(pack, path):
    """One ingredient per line keeps a 30,000-name file reviewable in a diff."""
    def lines(items):
        return ",\n".join(json.dumps(item, ensure_ascii=False) for item in items)

    path.write_text(
        '{"version": ' + json.dumps(pack["version"]) + ',\n"ingredients": [\n'
        + lines(pack["ingredients"]) + '\n],\n"evidence": [\n' + lines(pack["evidence"])
        + '\n],\n"formulas": [\n' + lines(pack["formulas"]) + '\n],\n"model": '
        + json.dumps(pack["model"], ensure_ascii=False) + "}\n", encoding="utf-8")


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("glossary", type=Path)
    parser.add_argument("--seed", type=Path, default=DATA / "bootstrap.json")
    parser.add_argument("--formulas", type=Path, default=DATA / "formulas.json")
    parser.add_argument("--synonyms", type=Path, default=DATA / "label-names.json")
    parser.add_argument("--version", required=True)
    parser.add_argument("--model", required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    pack = build(glossary_names(args.glossary.read_text(encoding="utf-8")),
                 json.loads(args.seed.read_text(encoding="utf-8")),
                 json.loads(args.formulas.read_text(encoding="utf-8")),
                 json.loads(args.synonyms.read_text(encoding="utf-8")), args.version, args.model)
    write(pack, args.output)
    print(f"{len(pack['ingredients'])} ingredients in {args.output}")


if __name__ == "__main__":
    main()
