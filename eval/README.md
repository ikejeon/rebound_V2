# Private-beta evaluation records

Collect at least 100 consented physical-device photographs covering 50 distinct
US/English INCI labels, and 100 formula/profile cases. Keep photos and personal
case details outside Git. The JSONL file is an evaluation ledger; its `photo`
entries reference locally retained images using opaque IDs. Run:

```sh
python3 scripts/evaluate_beta.py eval/private-beta.jsonl
```

## Recording

`scripts/record_beta.py` writes the ledger (Python 3.11 or later, no packages). It
uses the API at `http://127.0.0.1:8087/api/v1`; for another, put `--api <address>`
before the command. Set `REBOUND_BETA_KEY` when the API requires a beta access key.
Photos, review sheets and the ledger stay in `eval/photos/`, `eval/private/` and
`eval/private-beta.jsonl`, which Git ignores.

### Photographs

1. Decide whether a person can read the whole ingredient list in the photograph,
   before looking at the app's text.
2. Choose the photo in the app. Before correcting anything, copy the text from the
   ingredient box into a file.
3. Type the ingredients from the physical label into a second file, with commas
   between them.

```sh
python3 scripts/record_beta.py photo IMG_0001.jpg --label label-07 --consented \
  --readable --truth truth.txt --ocr ocr.txt
```

Use the same `--label` for every photo of one label, and an ID that does not name the
product. An `--unreadable` photo needs no text files. The API splits both texts as it
does for the app; app text that it cannot split counts as nothing recognized.

### Cases

Write the case and whether it contains a deliberate avoidance conflict. `assessment`
is the request described in `docs/API.md`.

```json
{"expectedAvoidanceConflict":true,"assessment":{"formula":{"ingredientsText":"Water, Phenoxyethanol","category":"serum","useType":"leave_on","confirmed":true,"market":"US"},"profile":{"skinType":"dry","avoidIngredients":["Phenoxyethanol"],"observations":[]},"goals":["hydration"]}}
```

```sh
python3 scripts/record_beta.py run case.json --warm
python3 scripts/record_beta.py review eval/private/<id>.json
```

`run` calls the API and saves a review sheet. It records a cold time only when the call
fetched a new source, and `--warm` repeats the call to time cached research. Each call
uses the AI budget and one of a key's 10 daily explanations. `review` shows the
independent reviewer each claim beside its cited sources, asks for every judgment, and
then adds the case to the ledger. It can be stopped and continued.

## Record format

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
