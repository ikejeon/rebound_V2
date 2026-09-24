# Product sources, review and model publication

`bootstrap.json` contains manufacturer label facts and ingredient identities, not scientific approval of product suitability. Its immutable pack is `identity-2026-09-22`, model `pending-review-v1`. Do not change a published version in place; publish a new version.

## Source coverage

Checked 2026-09-22:

- [COSRX Advanced Snail 96 Mucin Power Essence](https://www.cosrx.com/products/advanced-snail-96-mucin-power-essence): ingredient declaration and manufacturer-declared concentrations. The manufacturer's product JSON identifies EAN 8809416470009 for 100 mL. Other package sizes have different barcodes. The seed retains only the checked 100 mL variant.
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
  --rebound.pack=reviewed-data/bootstrap.json \
  --rebound.command=import-candidates \
  --source=openbeautyfacts \
  --input=.local/openbeautyfacts-products-2026-09-22.jsonl.gz

java -jar backend/target/rebound-v2-0.1.0.jar \
  --rebound.pack=reviewed-data/bootstrap.json \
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
  --rebound.pack=reviewed-data/bootstrap.json \
  --rebound.command=publish-pack \
  --input=reviewed-data/next-reviewed-pack.json
```

Publication is transactional and refuses modifications to existing pack, formula, evidence or model versions. Publication does not activate a model. Activate explicitly with `ASSESSMENT_MODEL_VERSION=<published-version>` and restart the API; roll back by choosing the earlier version. Keep all referenced historical packs/evidence available so saved snapshots and replay stay intelligible.
