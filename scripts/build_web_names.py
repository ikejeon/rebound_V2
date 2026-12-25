#!/usr/bin/env python3
"""Write the names of a published pack in the compact form that the website's checker loads.

    python3 scripts/build_web_names.py reviewed-data/identity-2026-12-23.json \\
      ../rebound-landing/public/data/names.txt

The first line is the pack version. Each further line is one ingredient: its name, "=" and its ID
when that is not the name in lower case, and its other names, separated by tabs. The file holds
names only: no sources, formulas, evidence or models.
"""
import argparse
import json
from pathlib import Path

from build_identity_pack import key


def line(item):
    fields = [item["canonicalName"]]
    if item["id"] != key(item["canonicalName"]):
        fields.append("=" + item["id"])
    fields += item["aliases"]
    if any(set(field) & {"\t", "\n", "\r"} for field in fields):
        raise SystemExit(f"{item['id']} holds a separator")
    if any(alias.startswith("=") for alias in item["aliases"]):
        raise SystemExit(f"{item['id']} has a name that starts with an equals sign")
    return "\t".join(fields)


def names_file(pack):
    return "\n".join([pack["version"], *(line(item) for item in pack["ingredients"])]) + "\n"


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("pack", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    pack = json.loads(args.pack.read_text(encoding="utf-8"))
    args.output.write_text(names_file(pack), encoding="utf-8")
    print(f"{len(pack['ingredients'])} ingredients in {args.output}")


if __name__ == "__main__":
    main()
