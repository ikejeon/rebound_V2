#!/usr/bin/env python3
"""Check the private-beta OCR, source, conflict, and latency release gates."""

import argparse
from collections import Counter
import json
from math import ceil
from pathlib import Path
import sys
import unicodedata


def normalized(tokens):
    return Counter(unicodedata.normalize("NFKC", token).casefold().strip() for token in tokens)


def percentile(values, fraction):
    ordered = sorted(values)
    return ordered[ceil(len(ordered) * fraction) - 1]


def evaluate(path):
    photos = []
    cases = []
    for number, line in enumerate(path.read_text().splitlines(), 1):
        if not line.strip():
            continue
        record = json.loads(line)
        if record.get("kind") == "photo":
            photos.append(record)
        elif record.get("kind") == "case":
            cases.append(record)
        else:
            raise ValueError(f"line {number}: expected photo or case")

    if not all(photo.get("consented") is True for photo in photos):
        raise ValueError("Every photograph needs recorded tester consent")
    if not all(case.get("reviewer") and case.get("independentReview") is True for case in cases):
        raise ValueError("Every case needs an independent named reviewer")

    readable = [photo for photo in photos if photo.get("readable") is True]
    total_tokens = sum(len(photo["truthTokens"]) for photo in readable)
    matched = sum(sum((normalized(photo["truthTokens"]) &
                       normalized(photo["ocrTokens"])).values()) for photo in readable)
    recall = matched / total_tokens if total_tokens else 0

    claims = [claim for case in cases for claim in case["claims"]]
    supported = sum(claim["supported"] is True for claim in claims)
    claim_support = supported / len(claims) if claims else 0
    fabricated = sum(any(source not in case["availableSourceIds"]
                         for source in claim["sourceIds"]) or not claim["sourceIds"]
                     for case in cases for claim in case["claims"])
    consequential_unsupported = sum(claim["consequential"] is True and
                                    claim["supported"] is not True for claim in claims)
    seeded = sum(case["expectedAvoidanceConflict"] is True for case in cases)
    missed = sum(case["expectedAvoidanceConflict"] is True and
                 case["observedAvoidanceConflict"] is not True for case in cases)
    uncertainty_missed = sum(bool(case["uncovered"]) and
                             case["uncertaintyVisible"] is not True for case in cases)
    latency = {kind: [case["latencyMs"][kind] for case in cases
                      if kind in case.get("latencyMs", {})]
               for kind in ("basic", "warm", "cold")}
    p95 = {kind: percentile(values, 0.95) if values else None
           for kind, values in latency.items()}

    gates = {
        "at_least_100_photos": len(photos) >= 100,
        "at_least_50_labels": len({p["labelId"] for p in photos}) >= 50,
        "at_least_80_readable_photos": len(readable) >= 80,
        "at_least_100_cases": len(cases) >= 100,
        "at_least_20_seeded_conflicts": seeded >= 20,
        "ocr_recall_at_least_95_percent": recall >= 0.95,
        "no_fabricated_citations": fabricated == 0,
        "no_missed_seeded_conflicts": missed == 0,
        "claim_support_at_least_95_percent": claim_support >= 0.95,
        "no_unsupported_consequential_claims": consequential_unsupported == 0,
        "uncertainty_visible": uncertainty_missed == 0,
        "basic_p95_under_2_seconds": len(latency["basic"]) >= 20 and p95["basic"] < 2000,
        "warm_p95_under_15_seconds": len(latency["warm"]) >= 20 and p95["warm"] < 15000,
        "cold_p95_under_45_seconds": len(latency["cold"]) >= 20 and p95["cold"] < 45000,
    }
    return {
        "counts": {"photos": len(photos), "readable": len(readable),
                   "labels": len({p["labelId"] for p in photos}),
                   "cases": len(cases), "claims": len(claims), "seededConflicts": seeded},
        "ocrRecall": recall, "claimSupport": claim_support,
        "fabricatedCitations": fabricated, "missedConflicts": missed,
        "unsupportedConsequentialClaims": consequential_unsupported,
        "p95Milliseconds": p95, "gates": gates, "passed": all(gates.values()),
    }


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("records", type=Path, help="Consented, reviewed JSONL evaluation records")
    arguments = parser.parse_args()
    try:
        result = evaluate(arguments.records)
    except (OSError, ValueError, KeyError, TypeError, json.JSONDecodeError) as error:
        parser.error(str(error))
    print(json.dumps(result, indent=2))
    sys.exit(0 if result["passed"] else 1)
