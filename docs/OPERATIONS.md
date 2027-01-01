# Operations and remaining release work

## Local service

The Compose database is isolated from older Rebound databases. Flyway applies forward migrations. Startup loads the configured immutable data pack and fails if the selected model is missing. API health: `/actuator/health`; aggregate metrics: `/actuator/metrics` from loopback only. Metrics contain no product names, profiles, ingredient declarations, photos or request IDs tied to users. Application request-body logging is disabled.

The API can also run from the built JAR at the workspace root:

```sh
java -jar backend/target/rebound-v2-0.1.0.jar --rebound.pack=reviewed-data/identity-2026-12-25.json
```

Stop that process before rebuilding the same JAR. For deployment, use immutable container images so a running classloader never reads a replaced artifact.

Configuration: `DATABASE_URL`, `DATABASE_USER`, `DATABASE_PASSWORD`, `PORT`, `REBOUND_PACK`, `ASSESSMENT_MODEL_VERSION`, `REQUESTS_PER_MINUTE`. Compose's `.env` controls `DB_PORT`, `API_PORT`, `DB_PASSWORD`, `ASSESSMENT_MODEL_VERSION`, `REQUESTS_PER_MINUTE`, and the beta and AI settings in `.env.example`. The deployment image includes the reviewed pack at `/data/identity.json`.

For the private beta, set `REBOUND_ENVIRONMENT=production` and `BETA_AUTH_ENABLED=true` at runtime. AI is off until you also set `DEEPSEEK_API_KEY`, `TAVILY_API_KEY` and `AI_ENABLED=true`; do that when the keys and monitoring are ready. `AI_BUDGET_USD=50` is the UTC calendar-month spending limit for DeepSeek and Tavily; configure external provider billing caps too. Reading label photos with AI has its own switch: it is off until you set `ANTHROPIC_API_KEY` and `PHOTO_AI_ENABLED=true`, and its cost counts towards the same limit. Switch it on only after you have published the privacy policy and the store answers that mention it (`PRIVACY.md`, `STORE.md`). Production fails startup if beta authentication is disabled or enabled AI lacks keys. The Render Blueprint supplies `RENDER_DATABASE_URL`; the application converts it to JDBC properties at startup without logging credentials.

Issue an invitation with `java -jar app.jar --rebound.command=issue-beta-token` in a trusted environment with database access. The command prints a token ID and one-time access key. Revoke with `--rebound.command=revoke-beta-token --token-id=<UUID>`. With Compose, run the same commands as `docker compose run --rm api --rebound.command=issue-beta-token`; the steps for Render are below. Only key hashes are stored. Clearing local profile/history does not revoke beta access.

When a tester asks you to delete their records, run `--rebound.command=delete-beta-token --token=<key or token ID>`. It deletes the key and its usage, and the key stops working; revoking keeps both. The server itself deletes the minutes of use after a day and keeps the number of AI requests per day until the key is deleted, so delete all keys when the beta is over. No command lists them, so note the ID of each key that you issue, without the tester's name: the privacy policy says that you can't tell whose key is whose. Older backups still contain deleted keys, so note what you passed to the command and delete it again after restoring one.

Production quotas are 10 identity checks, 10 explanations and 30 photo readings per key per UTC day, and five AI requests of any kind per minute. The monthly ledger reserves peak-price maximums before each provider call, counts uncertain failures conservatively, alerts at 80%, and blocks new paid calls at the cap. Basic assessments and saved results remain available. Review aggregate `rebound.ai.*` metrics and provider dashboards without request bodies or profiles. Set `AI_ENABLED=false` and `PHOTO_AI_ENABLED=false` and restart the service to stop new AI work during an incident. Without photo reading, the app no longer offers it, and phones read the photos.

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

`render.yaml` defines a paid Java API and PostgreSQL 17 in Render Ohio, health checks, manual deploys, and runtime secret prompts. `docker build -f backend/Dockerfile .` builds the image locally. These steps follow Render's documentation of 2026-12-25 and have not been tried on a Render account:

1. Run CI, then link an owner-controlled Git repository to the Blueprint. Render creates the database and deploys the service at once; AI is off. Then set Auto Sync to No on the Blueprint's Settings page. Otherwise each push that changes `render.yaml` is deployed at once. A sync also puts back every value that `render.yaml` lists, such as `AI_BUDGET_USD`, so change those in the file and not in the dashboard.
2. For each later version, run CI, export the database, then deploy the tested revision manually.
3. Issue a key for each tester in the service's Shell, or over SSH. The first line must print `ready`; if it doesn't, that shell lacks the service's settings, and the second line fails without changing anything.

   ```sh
   test -n "$RENDER_DATABASE_URL" && echo ready
   java -jar /app/app.jar --rebound.command=issue-beta-token
   ```

   Do not use a one-off job for this: Render keeps its output, and with it the key, in the logs.
4. When the provider keys and monitoring are ready, add `AI_ENABLED` with the value `true` on the service's Environment page and choose "Save and deploy". Set it to `false` in the same way during an incident; "Save only" changes nothing until the next deploy. A sync leaves this setting alone, because `render.yaml` doesn't list it. `PHOTO_AI_ENABLED` works in the same way.

Confirm HTTPS, `/actuator/health`, rejected unauthenticated API calls, a valid invitation, AI cache miss/hit, budget metrics, and rollback before distributing builds. Only `/actuator/health` is externally exposed; keep proxy and observability tools from recording bodies.

Signed TestFlight and Play internal builds require owner-managed developer accounts and release credentials. Set `API_BASE_URL=https://<service>/api/v1` in each release build, `PRIVACY_URL` to the published privacy policy, and `SUPPORT_URL` to your support page or to `mailto:<support address>`. The last two add the links "Read the full privacy policy" and "Report a problem" to the "How Rebound works" page; all provider/database secrets stay server-side. Store Android signing values in CI secrets and configure the iOS signing team in Xcode. Open saved results offline on physical iPhone and Android devices before inviting testers.

Before each release, open the `sourceUrl` of every formula in the data pack; the app links to it as "Product page". Published formulas can't be changed, so if a page has moved, publish a new version of the formula with the new address.

## Checked before the beta

On 2026-12-22, with production settings in local containers: an upgrade from the previous image, rejected missing, wrong and revoked keys, a valid invitation, backup and restore with matching row counts, and rollback to the previous image. CI builds the Android and iOS release apps without signing them.

On 2026-12-25, with production settings in a local container of 2 GB: the service starts without `AI_ENABLED`, and stops with a message when AI is on without keys. Keys were issued and revoked from a shell in the running container. A test SSH server accepted a login as the image's user.

Ingredient recognition was measured on 3,376 US labels from Open Beauty Facts, which are not part of this repository: 88% of the names and every name on 44% of the labels were recognized, against 7.5% and none with the first pack. Half of the checks of a clean label took 2 ms or less, and half of those of a badly misread one 10 ms or less. A label with 250 unknown names takes about 0.4 s.

Label photos were measured on 2026-12-23 with the app's own text reader (Google ML Kit, in an Android emulator) on package photos from Open Beauty Facts, compared with the ingredient text that its contributors typed. The rules were adjusted on 150 photos and then checked on 150 others:

| 149 usable photos that were not used for adjusting, 2,899 names | Before | Now |
|---|---|---|
| Names recognized at once | 26% | 45% |
| Including corrections that the app offers | 26% | 64% |
| Photos with nine in ten names, including corrections | 7 | 54 |
| Entries that are not ingredients, on average | 11.7 | 2.8 |
| An avoided ingredient on the label raises no warning | 59% | 22% |

The last row checks 28 commonly avoided names. In most of the remaining cases the phone's text reader did not find the name in the photo, so the app keeps asking the user to compare the list with the package. 82% of the offered corrections name an ingredient of the label, which is why none is applied without the user. These photos are at most about 1,600 pixels wide and often show the whole package; the app keeps up to 4,096. They are not the consented photo set that the beta gate needs (`eval/README.md`), and the typed texts have mistakes of their own. Photos: Open Beauty Facts contributors, CC BY-SA 3.0; data: Open Database License. Neither is included here.

Reading photos with AI was measured on 2026-12-28 on 147 of these photos. The app's own code prepared each photo, and a local server sent it to Anthropic:

| Names on the label | Phone | AI |
|---|---|---|
| 37 photos that were used to choose the AI settings, 653 names: recognized at once | 53% | 98% |
| An avoided ingredient on the label raises no warning | 15% | 1% |
| 109 other photos, 2,156 names: recognized at once | 42% | 92% |
| An avoided ingredient on the label raises no warning | 22% | 5% |

One more photo had no name to compare. In three photos where the two lists differed most, the AI had copied the package correctly and the typed list was out of date, so the real share is somewhat higher. The AI was unsure of at least one name in 49 of the 147 photos and says which. Half of the answers took 1.9 seconds or less and the longest 4.4, sent from a computer; a photo cost $0.0006 on average, and sending it takes about 0.5 MB. Reading was not yet tried with photos taken by the app on a real phone. Repeat the measurement after changing the model, the prompt or the size of the photo in `LabelReader` and `photo_reader.dart`.

On 2026-12-22 the prompts of `explanation-v3` were checked against the real DeepSeek model, with PubMed abstracts in place of Tavily results: all 24 explanation requests for 12 formulas succeeded, and no claim was filed under the wrong ingredient. The Tavily API itself has not been called. Mock providers always follow the rules in `AiOutput`, so repeat a check with the real model after changing a prompt, a model or those rules. That is due now: the prompts and rules of `explanation-v4` are stricter and have only been tested with mock providers.

## Before external beta distribution

1. Collect a consented 100-photo/50-label OCR set and 100 formula/profile explanation cases, recorded with `scripts/record_beta.py`, then run the evaluation gate; `eval/README.md` explains both. Obtain independent cosmetic-science or dermatology review of claim/source support and consequential conclusions. The pending numerical scoring model remains outside this beta gate.
2. Validate physical devices: camera permission denial/recovery, barcode detection, OCR under glare and on curved labels, incomplete or foreign-language labels, backgrounding, offline saved results, slow AI, and accessibility. Automated native tests bypass optical capture.
3. Provision the Render Blueprint and provider accounts, configure provider billing caps, repeat the backup and rollback rehearsal there, set aggregate alerts, and compare local spending with provider dashboards.
4. Provide owner-controlled bundle identifiers and signing identities. Approve the app icon (`mobile/icon/icon.svg`), complete and publish the privacy policy (`docs/PRIVACY.md`), publish a support page with an address that someone reads, and approve the store texts and privacy answers (`docs/STORE.md`). Anthropic's and DeepSeek's terms make the owner responsible for telling users about them and having their consent. Android release signing reads environment variables; iOS signing uses the owner's Xcode team. Review native SDK diagnostics and disclosures.
5. Invite five testers for three days. Resolve critical issues, then expand to 25 for the remaining two-week beta. Recheck latency and source support before declaring the beta gate complete.

No cloud infrastructure, developer-account registration, external publication, reviewer endorsement or validated numerical suitability predictions are implied by a successful local build.

Android signing variables: `REBOUND_KEYSTORE_PATH`, `REBOUND_KEYSTORE_PASSWORD`, `REBOUND_KEY_ALIAS`, `REBOUND_KEY_PASSWORD`. Supply these through the local environment or CI secret store. Without them, release artifacts are unsigned. iOS signing is configured through the owner's Xcode team; no team has been selected here.
