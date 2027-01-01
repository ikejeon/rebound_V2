# API contract

All routes use `/api/v1`. Production beta requests require `Authorization: Bearer <invitation key>`; local development can disable beta authentication. Public endpoints do not modify the reviewed catalog, model, or evidence. No profile/history CRUD endpoints exist. `/actuator/health` remains public for deployment health checks.

| Method / route | Purpose |
| --- | --- |
| GET `/products` | Up to 100 source-checked formulas for the discovery shelf |
| GET `/products/lookup?barcode=8809416470009&market=US` | GTIN lookup; zero, one, or multiple formula versions requiring confirmation |
| GET `/ingredients?query=shea` | Up to eight ingredient names to offer while someone types, best match first |
| GET `/labels/read` | `{"available": true}` if this service has photos read by AI |
| POST `/labels/read` | Have AI copy the ingredient list from a photo, sent as an `image/jpeg` body |
| POST `/formulas/resolve` | Resolve names, preserve unknown entries, and return a formula snapshot |
| POST `/formulas/identify` | Suggest source-backed corrections for unknown token names without changing the label; the app no longer calls it |
| POST `/assessments` | Return findings, goal assessments, uncertainty and immutable version identifiers |
| POST `/assessments/explanation` | Research/cache general formula facts and generate a transient personal explanation |
| GET `/evidence/{id}` | Source reference, scope, summary and reviewer metadata |
| GET `/assessment-models/current` | Currently activated model and its review metadata |

Example assessment:

```json
{
  "formula": {
    "formulaId": "cosrx-snail96-100ml-us-2026-12-25",
    "category": "essence",
    "useType": "leave_on",
    "confirmed": true,
    "market": "US"
  },
  "profile": {
    "skinType": "dry",
    "avoidIngredients": ["Phenoxyethanol"],
    "observations": []
  },
  "goals": ["hydration", "sensitivity"]
}
```

For an unknown product, omit `formulaId` and supply `ingredientsText`, plus an optional `labelName` to distinguish saved products. The name is a user label, not verified product identity. Resolve uses the same `formula` object directly. When editing a catalog formula, supply its ID and the corrected text/category/use; edits discard the old formula's source verification and declared concentrations. Label notation is understood where every recognized form means the same ingredient: `Water (Aqua, Eau)`, `Parfum/Fragrance`, `Cocos Nucifera (Coconut) Oil`, footnote marks, a leading "organic" and a trailing percentage. `Fragrance (Limonene)` names two ingredients, so it stays unresolved. Names are separated by commas, semicolons, bullets, line breaks, or spaced dashes when a label uses mostly those; a bracket without its partner is an ordinary character. Two misprints are repaired because every word stays as it is: a known name that continues on the next line is joined, and names without a comma between them are separated when each is known (`Sodium Benzoate Citric Acid`), so `ingredients` can hold more or fewer entries than the text has separators. No spelling correction silently changes ingredient identity: an unclear entry stays in `unresolved`, and `suggestions` offers a correction as `{tokenIndex, raw, proposedName}`. That is the one known name closest to the entry or, for an entry that holds several names, all of them separated by commas (`Llmonene Parfurn` gives `Limonene, Parfum`), including the parts that remain unclear. Assessment identity includes the catalog formula version ID (or the custom label name), so products with equivalent ingredient declarations do not overwrite each other's saved results.

Profiles support `unknown`, `dry`, `oily`, `combination`, or `normal` skin type. Observations have `kind`, `value`, `source: "self_report"` and an ISO `observedAt` timestamp. They are not clinical diagnoses. The nine goal identifiers are defined in `Contracts.GOALS` and `mobile/lib/models.dart`.

Use distinct label names for different unknown products. Repeated unnamed, identical declarations represent the same saved snapshot; Rebound cannot infer a brand or product identity from ingredients alone.

Responses distinguish `assessable`, `conditional`, `insufficient_information`, and `outside_scope`. `overallScore` and every goal's `score` are nullable: null is never zero. An explicit avoidance conflict suppresses the overall score. Each avoided name produces at most one finding: `avoidance_conflict` when the label lists it under any known name, or lists a member of an avoided group; `possible_avoidance` when an entry is related to it, only contains its words ("Alcohol" and Cetearyl Alcohol, "sulfates" and Zinc Sulfate) or may hold a misspelling of it (`suggestions` offers one of its names, or part of an unresolved entry differs from one by at most a letter in five); or `unresolved_preference` when the name is not recognized and nothing resembles it. Missing information, unrecognized preferences, unknown categories/use, and unmatched reviewed cases prevent numerical scoring. Sunscreen/drug efficacy is outside this method's scope.

The groups are "parabens", "sulfates" (the cleansing ones), "silicones", "iron oxides", "retinoids", "formaldehyde releasers", "isothiazolinones", "fragrance allergens", "beta hydroxy acids" and denatured alcohol under any of its names. `possible_avoidance` says how an entry is related: another retinoid for "Retinol", a releaser for "Formaldehyde", salicylic acid for "BHA", plain alcohol for "Alcohol Denat.", another part of the same plant for an oil or extract, or a color number that the avoided color shares. What an entry says is not in the product, as in "Paraben-Free" or "no sulfates", does not count as listed; when it is unclear where such a claim ends, the rest is `possible_avoidance`. A claim that goes on after a comma is not recognized as one.

Reproducibility uses the formula snapshot/hash, canonical profile/hash, selected goals, immutable model, evidence and normalization versions. `assessedAt` changes on reassessment; assessment identity and findings are stable for identical inputs and versions. Send `modelVersion` to reproduce a historical model. Saved snapshots remain readable even after the current model changes.

`/labels/read` passes the photo to Anthropic and stores neither the photo nor the list. The app sends one only after the user has turned that on, and removes its metadata first; other clients must do the same. The answer is `{status, ingredients, unsure, complete}`. `status` is `unavailable`, with an empty list, when reading photos is switched off, fails, or gives an answer that was refused or cut off; the app then reads the photo on the phone. `ingredients` holds the names in printed order, as they are printed. `[?]` in a name stands for letters that were unreadable, and `/formulas/resolve` never recognizes such an entry. `unsure` repeats the names to compare with the package first, and `complete` is false if the list may go on outside the photo or a name was left out. The list is still AI output: the user has to compare and confirm it. An answer can take up to 40 seconds.

`/formulas/identify` accepts the same object as `/formulas/resolve`. It returns `formulaHash`, `status`, `suggestions` (token index, original text, proposed name, source IDs), `unresolved`, `sources`, and `knowledgeRevision`. Suggestions require explicit user acceptance and a new label confirmation. Existing reviewed ingredient IDs are unchanged.

`/assessments/explanation` accepts `{ "assessment": <assessment request>, "knowledgeRevision": <optional revision> }`. The server revalidates the assessment request and does not pass `labelName` on. Its response contains `assessmentId`, `explanationId`, `knowledgeRevision`, `status` (`available`, `partial`, or `unavailable`), `summary`, `summarySourceIds`, sourced `claims`, `conflicts` that only a suggested spelling correction reveals (the assessment reports the rest), `sources`, `uncovered`, model/prompt versions, generation time, and an optional reason. It has no score field. A claim is shown only if it names its ingredient, that ingredient is on the label, and a cited source names it too; claims about water or medical conditions, and claims that judge how well something suits a person, are left out. A whole reply is refused if its summary does that, or if it has a percentage, a rating, a web address or a claim to treat something. `uncovered` lists every ingredient on the label, except water, that no claim explains; `status` is `available` only when it is empty. A supplied revision must match the formula cache key. Profiles and generated personal text are not retained by the API; formula facts and short source excerpts are. Historical knowledge revisions remain available for saved snapshots, except those from before migration V6, which deleted them because they held label text.

AI failure leaves `/assessments` available. New successful research expires after 30 days; a successful no-evidence search expires after 24 hours. A failed search or model call is not recorded as no evidence; research that lacks an ingredient for that reason expires after 10 minutes. Tavily is asked for the known names of ingredients only. DeepSeek also sees unclear entries, as the label spells them, if they are known names with at most a letter in five and no more than six letters wrong. Any other entry is neither sent on nor stored, and counts as not explained. Shared cache keys exclude product name, barcode and profile. Source entries are web references, not reviewer-approved scoring evidence.

Invalid input returns 400, missing/invalid beta credentials 401, missing resources 404, oversized bodies 413, and rate/budget limits 429 with `Retry-After`. POST bodies are limited to 64 KiB, photos to 4 MiB, label text to 12,000 characters. The limiter allows 120 requests/minute by default, counted per invitation key, or per IP address when beta authentication is disabled. It is kept in memory by each API instance. Authenticated AI calls also have shared per-token quotas and a global monthly spending cap. Clients should retry explicitly and preserve locally saved data during outages.
