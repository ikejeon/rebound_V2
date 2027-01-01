# Product sources, review and model publication

These packs contain manufacturer label facts and ingredient names, not scientific approval of product suitability. Do not change a published version in place; publish a new version.

| File | Pack / model | Ingredient names |
| --- | --- | --- |
| `identity-2026-12-25.json` (current) | `identity-2026-12-25` / `pending-review-v4` | 29,551 |
| `identity-2026-12-23.json` | `identity-2026-12-23` / `pending-review-v3` | 29,728 |
| `identity-2026-12-22.json` | `identity-2026-12-22` / `pending-review-v2` | 29,728 |
| `bootstrap.json` (first pack, and the source of the first 15 names) | `identity-2026-09-22` / `pending-review-v1` | 15 |

## Ingredient names

Most names come from the EU glossary of common ingredient names, [Commission Implementing Decision (EU) 2022/677](http://data.europa.eu/eli/dec_impl/2022/677/oj). Source: EUR-Lex, © European Union, reused under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/); names were converted from capitals, and those over 100 characters left out. A name in the glossary is only a recognized name. It says nothing about safety or effect.

`label-names.json` adds everyday and US names. Each was accepted only when the FDA's substance registry files both names under one record (checked 2026-12-22, 2026-12-23 and 2026-12-25), with these exceptions, each with its own source: beeswax (21 CFR 184.1973), white petrolatum (21 CFR 172.880), flavor and fragrance (21 CFR 701.3), ultramarines (21 CFR 73.2725), carmine and the single iron oxides (Annex IV of Regulation (EC) No 1223/2009), the numbers of D&C Orange No. 5, Red No. 21 and Red No. 22 (21 CFR 74.1255, 74.1321 and 74.1322 name the substance, the registry gives its number), "Ferric Ferrocyanide (CI 77510)" as labels write it (the registry has the number only in the record of Ferric Ammonium Ferrocyanide, and the code raises a question between the two), and plain wording variants of water, glycerin, fragrance, flavor, tocopheryl acetate and denatured alcohol. The check rejected plausible pairs such as Kaolin and CI 77004 (registered as bentonite), and Retinol and Vitamin A (separate records). "Vitamin E" has a record of its own and can mean tocopherol or its acetate, so it stays unrecognized.

Since `identity-2026-12-25`, glossary names that the registry files under one record are one ingredient, such as Rosin and Colophonium, or Ceramide 3 and Ceramide NP. This covers the records with a name printed on at least one label in the Open Beauty Facts data. Some names stay apart although they share a record, because the names themselves say that they differ or the record is doubtful:

- Alcohol and denatured alcohol. The code links them: avoiding one raises a question about the other.
- Forms and preparations: Silica, Quartz and Sand; Sodium Chloride and Sea Water; Calcium Carbonate, Chalk and Hydrolyzed Pearl; Kaolin and Argilla; colloidal silver, gold and sulfur; a plant's oil, butter, extract, powder and water.
- Different parts of a plant, such as Punica Granatum Extract and its bark, and different species, such as Cucurbita Maxima and Cucurbita Pepo.
- Different numbers or salts, such as PEG-32 and PEG-33, Glyceryl Behenate and Dibehenate, or Diethylhexyl Malate and Maleate.
- Iron Oxides and CI 77491, which the code treats as a group, and CI 77004, which the EU uses for a kaolin-like clay and the registry for bentonite.

Entries marked `"addition": true` are names that US rules use and the EU glossary lacks: "Iron Oxides" and certified colors such as D&C Red No. 7.

Measured on 3,376 US labels from Open Beauty Facts, `identity-2026-12-23` recognized 88% of entries, the pack before it 85% and the first 7.5%. On a different set of 3,716 US labels the current pack and code recognize 85.0% of entries, the ones before 84.9%. On 759 recently updated US products `identity-2026-12-23` recognized 94%. Much of the rest is not an ingredient: addresses, directions and scanning errors. Rebuild the pack with `scripts/build_identity_pack.py`, which documents the download.

The website (`rebound-landing`) checks labels in the browser with these names and a copy of the matching. After publishing a new pack, or changing how names or avoided ingredients are matched:

1. Write its names file: `python3 scripts/build_web_names.py reviewed-data/<pack>.json ../rebound-landing/public/data/names.txt`.
2. Record the shared results, as `WebCheckerParityTest` describes, and copy `web-checker-results.json` to `../rebound-landing/tests/recorded-results.json`.
3. Run `npm test` there. It fails until the copy gives the same results.

## Source coverage

The products are in `formulas.json`, which goes into each new pack. Checked 2026-09-22, the first one again on 2026-12-25 because its page had moved:

- [COSRX Advanced Snail 96 Mucin Power Essence](https://www.cosrx.com/products/advanced-snail-96-mucin-power-essence-new-original): ingredient declaration and manufacturer-declared concentrations. The manufacturer's product JSON identifies EAN 8809416470009 for 100 mL. Other package sizes have different barcodes. Only the checked 100 mL variant is kept.
- [The Ordinary 100% Plant-Derived Squalane](https://theordinary.com/en-us/100-plant-derived-squalane-face-oil-100398.html): single-ingredient declaration. No unchecked barcode is assigned.
- [FDA Cosmetics Labeling Guide](https://www.fda.gov/cosmetics/cosmetics-labeling-regulations/cosmetics-labeling-guide): label-interpretation reference. It is not product-specific suitability evidence.

Broader acquisition:

- [Open Beauty Facts bulk export](https://static.openbeautyfacts.org/data/openbeautyfacts-products.jsonl.gz): the 2026-09-22 download contains 75,613 JSONL records. It includes user-contributed observations of varying completeness; it is not a verified US skincare inventory. Raw source records remain in a separate review queue. See [the official product-category API documentation](https://openfoodfacts.github.io/openfoodfacts-server/api/tutorials/scanning-cosmetics-pet-food-and-other-products/) and source licensing/attribution requirements before redistribution.
- [CosmEthics API](https://cosmethics.com/api/): possible licensed barcode/formula feed to evaluate for actual US and imported-brand coverage. No commercial subscription or live integration has been purchased or configured.
- Brand/manufacturer exports can enter the same candidate pipeline. Barcode identity services alone do not establish an ingredient formula. Ingredient reference databases must not be treated as whole-product efficacy approvals.

Old AI-enriched Rebound catalogs are not promoted into reviewed evidence. Candidate source rows retain their original JSON, source key and content hash. Repeated observations deduplicate without overwriting history. Source rights and attribution remain part of the publication decision.

The local import completed at checkpoint 75,613: **75,612 source observations and one quarantined empty-identity row**. Source-checked public formula coverage remains two products. A source record is not necessarily a distinct, current, complete or in-scope skincare product.

An initial coverage query found nonempty `ingredients_text` on 20,757 records and an `en:united-states` country tag on 5,009 records. Those counts are independent and unverified; they show why total feed size is not a coverage claim. Other language-specific ingredient fields may exist and have not been audited. Prioritize authoritative formula review and imported-brand coverage over displaying the entire feed.

## Import and review

Run commands from the workspace root after `cd backend && mvn package`:

```sh
java -jar backend/target/rebound-v2-0.1.0.jar \
  --rebound.pack=reviewed-data/identity-2026-12-25.json \
  --rebound.command=import-candidates \
  --source=openbeautyfacts \
  --input=.local/openbeautyfacts-products-2026-09-22.jsonl.gz

java -jar backend/target/rebound-v2-0.1.0.jar \
  --rebound.pack=reviewed-data/identity-2026-12-25.json \
  --rebound.command=export-review-queue \
  --output=.local/review-queue.jsonl
```

The importer streams plain JSONL or `.gz`; accepted source names are `openbeautyfacts`, `manufacturer_export`, and `licensed_feed`. Each candidate needs `code` or `id`. Records without either are preserved in `import_rejections` with their job, row number, raw content and reason; they do not stop valid records from importing. Invalid JSON or oversized rows still fail the job for inspection. Jobs are identified by source/file hash, checkpoint transactionally, and use expiring fenced leases. Re-run the exact command after failure; a crashed worker's lease expires after five minutes. Completed imports are no-ops. Export refuses to overwrite an existing file. Imports never make products available to barcode lookup automatically.

Review the candidate against a dated authoritative label; establish GTIN, brand/name/size, market, formula revision, complete ingredient text, category and rinse/leave-on use. Only retain source-backed concentrations. Resolve ingredient identities conservatively and record source links. Add reviewed formulas and identities to a new pack. Formula version IDs are immutable.

## Scientific publication gate

An approved model requires two distinct named reviewers, their disciplines, review dates and protocol links, a rubric URL, a validation-report URL, reviewed evidence for every scoring rule, and explicit aggregation policy. These are provenance checks in software, not verification of credentials or scientific merit; an accountable human publication process must verify those documents.

Current rules match an exact normalized formula hash, skin type, canonical avoidance list, observation key/value set and goal. Unknown/unmatched cases remain unscored. Timestamps are retained in profile snapshots but not used to infer skin changes. `mean_all_selected` is the only implemented optional aggregation; it runs only when every requested goal is scored and there is no avoidance conflict. Reviewers must explicitly approve its meaning before using it.

Do not publish fabricated reviews to switch on the UI. A general predictive scoring engine still needs its scientific specification, implementation and validation; the current case table is intentionally not presented as that engine.

```sh
java -jar backend/target/rebound-v2-0.1.0.jar \
  --rebound.pack=reviewed-data/identity-2026-12-25.json \
  --rebound.command=publish-pack \
  --input=reviewed-data/next-reviewed-pack.json
```

Publication is transactional and refuses modifications to existing pack, formula, evidence or model versions. Publication does not activate a model. Activate explicitly with `ASSESSMENT_MODEL_VERSION=<published-version>` and restart the API; roll back by choosing the earlier version. Keep all referenced historical packs/evidence available so saved snapshots and replay stay intelligible.
