# Ingredient claims waiting for review

`ingredients/` holds what published sources say about the 300 ingredients that US cosmetic labels list most often: what they do, what to be careful about, and where each statement comes from.

**No person has reviewed these claims.** AI agents wrote them, and other AI agents checked them. They are candidates only: the app and the API don't read this folder, no score is derived from it, and nothing here may be shown to users before a qualified reviewer approves it.

## How the claims were made

1. **Ranking.** The backend's own name recognition counted each ingredient once per label on 3,519 different US labels from [Open Beauty Facts](https://world.openbeautyfacts.org/) (downloaded 2026-12-22, [ODbL](https://opendatacommons.org/licenses/odbl/1-0/)). `labels` is that count.
2. **Research.** One agent read papers in PubMed and official pages, and wrote one sentence for each finding.
3. **Check.** Another agent opened every source and judged the sentence against it: the same ingredient in the same form, the same direction and strength, the right kind of study and the right numbers. Claims that failed were dropped, not repaired.
4. **Comparison.** `scripts/check_ingredient_evidence.py --online` opened every source again and dropped claims whose quoted passage isn't in it word for word, whose title differs, or that were retracted.
5. **Still in force.** Quotes of the EU Cosmetics Regulation come from its text of 18 May 2026, and US rules from the federal regulations of 1 December 2026. One agent looked for newer reports behind the 100 cautions that rest on a safety panel, and another checked what it found. Three were dropped because the advice has since been withdrawn, and `conditions` names the newer report where there is one.

Result on 2026-12-24: 1,075 claims written, 997 kept. 133 ingredients have a `gap`.

Run step 4 again before a review. A claim that fails ends the check with exit code 1. A source that still can't be opened at the end is listed apart, with exit code 2: that says something about its server, not about the claim.

## One claim

| Field | Meaning |
|---|---|
| `status` | Always `pending_review` in this folder |
| `kind` | `effect` on skin, hair or teeth; `role` in the product; or `caution` |
| `text` | The claim in plain words |
| `evidenceType` | `systematic_review`, `review`, `human_trial` (with a comparison), `human_study`, `animal_study`, `lab_study`, `product_survey` (what labels list), `safety_assessment` (a panel such as CIR or the SCCS) or `official` (law or agency) |
| `conditions` | What was tested on whom, or where the rule applies |
| `source` | Title, publisher, year and link. `pmcid` means that the passage is in the full text and not in the abstract. |
| `passage` | The words of the source that support the claim most directly |

`gap` says what was looked for without a good result. An ingredient with a gap has no evidence *here*; that doesn't mean that it has no effect or no risk.

## What a reviewer should keep in mind

- Most claims rest on the abstract alone. Read the full paper before approving one.
- Laws and panel reports change. Check that a rule or a panel's advice still applies on the day you approve it.
- One claim cites one source. It doesn't weigh all the research, and other studies may disagree.
- A result at the tested concentration says little about a product, whose label doesn't state amounts.
- CIR, which wrote many of the safety assessments, is funded by the US cosmetics industry's trade association.
- Statements about treating a disease can turn a cosmetic into a drug under US law. `conditions` says when patients were studied.
- The labels were contributed by volunteers and include more soap, shampoo and toothpaste than sunscreen, so sunscreen filters such as zinc oxide rank below 300.
