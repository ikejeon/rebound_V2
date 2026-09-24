# Private-beta evaluation records

Collect at least 100 consented physical-device photographs covering 50 distinct
US/English INCI labels, and 100 formula/profile cases. Keep photos and personal
case details outside Git. The JSONL file is an evaluation ledger; its `photo`
entries reference locally retained images using opaque IDs. Run:

```sh
python3 scripts/evaluate_beta.py eval/private-beta.jsonl
```

Each line has `kind: "photo"` or `kind: "case"`. Example shapes:

```json
{"kind":"photo","id":"opaque-1","labelId":"opaque-product-1","consented":true,"readable":true,"truthTokens":["Water","Glycerin"],"ocrTokens":["Water","Glycerin"]}
{"kind":"case","id":"opaque-1","reviewer":"Reviewer initials","independentReview":true,"availableSourceIds":["source-hash"],"claims":[{"text":"Reviewer-inspected claim","sourceIds":["source-hash"],"supported":true,"consequential":false}],"expectedAvoidanceConflict":true,"observedAvoidanceConflict":true,"uncovered":[],"uncertaintyVisible":true,"latencyMs":{"basic":450,"cold":12000}}
```

Use the raw OCR tokenization before manual correction. For a case, the reviewer
checks the actual cited page against every factual claim and marks any unsupported
claim. A consequential claim concerns safety, treatment, suitability, or an
avoidance conflict. Include at least 20 deliberately seeded avoidance conflicts,
cases with missing evidence, 20 measured warm calls, 20 cold calls, and 20 basic
calls. The script checks sample sizes, 95% readable-label token recall, 95%
factual source support, zero fabricated citations, zero unsupported consequential
claims, zero missed seeded conflicts, displayed uncertainty, and p95 latency.

This ledger is not a substitute for reviewer judgment or physical camera testing.
