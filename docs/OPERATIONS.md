# Operations and remaining release work

## Local service

The Compose database is isolated from older Rebound databases. Flyway applies forward migrations. Startup loads the configured immutable data pack and fails if the selected model is missing. API health: `/actuator/health`; aggregate metrics: `/actuator/metrics` from loopback only. Metrics contain no product names, profiles, ingredient declarations, photos or request IDs tied to users. Application request-body logging is disabled.

The API can also run from the built JAR at the workspace root:

```sh
java -jar backend/target/rebound-v2-0.1.0.jar --rebound.pack=reviewed-data/identity-2026-12-23.json
```

Stop that process before rebuilding the same JAR. For deployment, use immutable container images so a running classloader never reads a replaced artifact.

Configuration: `DATABASE_URL`, `DATABASE_USER`, `DATABASE_PASSWORD`, `PORT`, `REBOUND_PACK`, `ASSESSMENT_MODEL_VERSION`, `REQUESTS_PER_MINUTE`. Compose's `.env` controls `DB_PORT`, `API_PORT`, `DB_PASSWORD`, `ASSESSMENT_MODEL_VERSION`, `REQUESTS_PER_MINUTE`, and the beta and AI settings in `.env.example`. The deployment image includes the reviewed pack at `/data/identity.json`.

For the private beta, set `REBOUND_ENVIRONMENT=production`, `BETA_AUTH_ENABLED=true`, `AI_ENABLED=true`, `DEEPSEEK_API_KEY`, and `TAVILY_API_KEY` at runtime. `AI_BUDGET_USD=50` is the UTC calendar-month spending limit for DeepSeek and Tavily; configure external provider billing caps too. Keep `AI_ENABLED=false` until the keys and monitoring are ready. Production fails startup if beta authentication is disabled or enabled AI lacks keys. The Render Blueprint supplies `RENDER_DATABASE_URL`; the application converts it to JDBC properties at startup without logging credentials.

Issue an invitation with `java -jar app.jar --rebound.command=issue-beta-token` in a trusted environment with database access. The command prints a token ID and one-time access key. Revoke with `--rebound.command=revoke-beta-token --token-id=<UUID>`. With Compose, run the same commands as `docker compose run --rm api --rebound.command=issue-beta-token`. Only key hashes are stored. Clearing local profile/history does not revoke beta access.

Production quotas are 10 identity checks and 10 explanations per key per UTC day, plus five AI requests per minute. The monthly ledger reserves peak-price maximums before each provider call, counts uncertain failures conservatively, alerts at 80%, and blocks new paid calls at the cap. Basic assessments and saved results remain available. Review aggregate `rebound.ai.*` metrics and provider dashboards without request bodies or profiles. Set `AI_ENABLED=false` to stop new AI work during an incident.

## Backup and recovery

```sh
./scripts/backup.sh .local/rebound-backup.dump
docker compose exec -T database createdb -U rebound rebound_restore_check
docker compose exec -T database pg_restore -U rebound -d rebound_restore_check < .local/rebound-backup.dump
docker compose exec -T database psql -U rebound -d rebound_restore_check -c 'select version from assessment_models;'
```

Restore into a new database first, inspect its model/formula/import counts, then configure an API instance against it and run `python3 scripts/smoke.py` (`REBOUND_SMOKE_URL` sets the address and `REBOUND_BETA_KEY` the access key). Backups do not contain device-local profiles or saved results. Keep the original database until recovery has been verified. Store production backups with encryption and retention appropriate to the chosen host.

Render's paid PostgreSQL plan provides point-in-time recovery. Before each schema migration, create a logical export from the Render Recovery page, retain an encrypted owner copy, and restore it into a separate database. Check restored table counts and API startup before deleting any prior instance. Roll back to a previous image only after checking schema compatibility.

## Deploying the private beta

`render.yaml` defines a paid Java API and PostgreSQL 17 in Render Ohio, health checks, manual deploys, and runtime secret prompts. `docker build -f backend/Dockerfile .` builds the image locally. Link an owner-controlled Git repository to the Blueprint; run CI first, export the database, then deploy the tested revision manually. Confirm HTTPS, `/actuator/health`, rejected unauthenticated API calls, a valid invitation, AI cache miss/hit, budget metrics, and rollback before distributing builds. Only `/actuator/health` is externally exposed; keep proxy and observability tools from recording bodies.

Signed TestFlight and Play internal builds require owner-managed developer accounts and release credentials. Set `API_BASE_URL=https://<service>/api/v1` in each release build, and `PRIVACY_URL` to the published privacy policy; all provider/database secrets stay server-side. Store Android signing values in CI secrets and configure the iOS signing team in Xcode. Open saved results offline on physical iPhone and Android devices before inviting testers.

## Checked before the beta

On 2026-12-22, with production settings in local containers: an upgrade from the previous image, rejected missing, wrong and revoked keys, a valid invitation, backup and restore with matching row counts, and rollback to the previous image. CI builds the Android and iOS release apps without signing them.

Ingredient recognition was measured on 3,376 US labels from Open Beauty Facts, which are not part of this repository: 88% of the names and every name on 44% of the labels were recognized, against 7.5% and none with the first pack. Half of the checks of a clean label took 2 ms or less, and half of those of a badly misread one 10 ms or less. A label with 250 unknown names takes about 0.4 s.

Label photos were measured on 2026-12-23 with the app's own text reader (Google ML Kit, in an Android emulator) on package photos from Open Beauty Facts, compared with the ingredient text that its contributors typed. The rules were adjusted on 150 photos and then checked on 150 others:

| 149 usable photos that were not used for adjusting, 2,899 names | Before | Now |
|---|---|---|
| Names recognized at once | 26% | 45% |
| Including corrections that the app offers | 26% | 64% |
| Photos with nine in ten names, including corrections | 7 | 54 |
| Entries that are not ingredients, on average | 11.7 | 2.8 |
| An avoided ingredient on the label raises no warning | 59% | 22% |

The last row checks 28 commonly avoided names. In most of the remaining cases the name cannot be read in the photo at all, so the app keeps asking the user to compare the list with the package. 82% of the offered corrections name an ingredient of the label, which is why none is applied without the user. These photos are at most about 1,600 pixels wide and often show the whole package; the app keeps up to 4,096. They are not the consented photo set that the beta gate needs (`eval/README.md`), and the typed texts have mistakes of their own. Photos: Open Beauty Facts contributors, CC BY-SA 3.0; data: Open Database License. Neither is included here.

The prompts were checked against the real DeepSeek model, with PubMed abstracts in place of Tavily results: all 24 explanation requests for 12 formulas succeeded, and no claim was filed under the wrong ingredient. The Tavily API itself has not been called. Mock providers always follow the rules in `AiOutput`, so repeat a check with the real model after changing a prompt, a model or those rules.

## Before external beta distribution

1. Collect a consented 100-photo/50-label OCR set and 100 formula/profile explanation cases, recorded with `scripts/record_beta.py`, then run the evaluation gate; `eval/README.md` explains both. Obtain independent cosmetic-science or dermatology review of claim/source support and consequential conclusions. The pending numerical scoring model remains outside this beta gate.
2. Validate physical devices: camera permission denial/recovery, barcode detection, OCR under glare and on curved labels, incomplete or foreign-language labels, backgrounding, offline saved results, slow AI, and accessibility. Automated native tests bypass optical capture.
3. Provision the Render Blueprint and provider accounts, configure provider billing caps, repeat the backup and rollback rehearsal there, set aggregate alerts, and compare local spending with provider dashboards.
4. Provide owner-controlled bundle identifiers and signing identities. Approve the app icon (`mobile/icon/icon.svg`), complete and publish the privacy policy (`docs/PRIVACY.md`), and approve the store texts and privacy answers (`docs/STORE.md`). DeepSeek's terms make the owner responsible for telling users about it and having their consent. Android release signing reads environment variables; iOS signing uses the owner's Xcode team. Review native SDK diagnostics and disclosures.
5. Invite five testers for three days. Resolve critical issues, then expand to 25 for the remaining two-week beta. Recheck latency and source support before declaring the beta gate complete.

No cloud infrastructure, developer-account registration, external publication, reviewer endorsement or validated numerical suitability predictions are implied by a successful local build.

Android signing variables: `REBOUND_KEYSTORE_PATH`, `REBOUND_KEYSTORE_PASSWORD`, `REBOUND_KEY_ALIAS`, `REBOUND_KEY_PASSWORD`. Supply these through the local environment or CI secret store. Without them, release artifacts are unsigned. iOS signing is configured through the owner's Xcode team; no team has been selected here.
