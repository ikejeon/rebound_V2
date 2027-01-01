# Rebound v2

A scan-first skincare assessment app, in a new workspace. The older Rebound repositories are untouched.

## What runs now

- Flutter app for iOS and Android: barcode lookup, on-device label reading that picks out the ingredient list, optional reading by AI, editable confirmation, assessment results, sources, local skin profile, saved snapshots, and comparison.
- Nine selectable goals: hydration, dryness, barrier support, sensitivity, oiliness, breakouts, pigmentation, texture, and visible aging.
- One Java 21 / Spring Boot backend and PostgreSQL database. Assessment requests are processed without storing profiles, photos, or personal explanations on the server.
- Versioned ingredient identities, formula provenance, evidence, and assessment models. Unknown inputs remain unknown. Explicit ingredient avoidance is separate from suitability and covers single ingredients and ten groups, such as parabens, sulfates and fragrance allergens (`docs/API.md` lists them).
- A resumable candidate import queue, review export, and immutable publication command. Candidate data cannot automatically become scoring evidence.
- Optional DeepSeek V4.1 Flash explanations grounded in retrieved source excerpts, with shared ingredient/formula research cache. Optional reading of label photos by Anthropic's AI, only after the user has turned it on. The beta API uses revocable invitation keys and a server-enforced AI/search budget.

**This is an engineering preview, not a validated predictive scoring product.** The bundled model is `pending-review-v4`; all numerical scores are unavailable. The current executor supports only exact, reviewer-approved formula/profile cases. A broadly applicable prediction method, calibration and validation must be specified with the scientific reviewers and implemented against that specification. There are no invented ingredient weights, default scores, or preference-match percentages.

## Run locally

Requirements: Docker, Java 21, Maven, Flutter 3.41.7 / Dart 3.11.5, plus the native platform SDK. iOS minimum is 15.5. Dependency resolutions are checked into `pubspec.lock` and `ios/Podfile.lock`.

From this directory:

```sh
docker compose up -d database
cd backend
mvn verify
mvn spring-boot:run
```

The API listens on `http://127.0.0.1:8087`. The local database is on port 55487. Defaults are development-only; see `.env.example`. If another project controls Java on macOS, select Java 21 with `export JAVA_HOME=$(/usr/libexec/java_home -v 21)`.

In another terminal:

```sh
cd mobile
flutter pub get
flutter run -d <device-id>
```

Debug defaults connect an Android emulator through `10.0.2.2:8087`, and an iOS simulator through `127.0.0.1:8087`. For a physical device, set `--dart-define=API_BASE_URL=https://your-service.example/api/v1`. Release builds require HTTPS. No secrets belong in Flutter defines.

Alternatively, `docker compose up --build` runs the API and database together; stop any host API already using 8087 first. `docker compose stop` retains data. Do not use `down -v` unless intentionally deleting this workspace's database.

## Architecture

```mermaid
flowchart LR
  F[Flutter: scan / confirm / results / compare] --> OCR[On-device OCR]
  F --> L[(Local SQLite: profile and saved snapshots)]
  F --> A[One Spring Boot application]
  A --> I[Identification and normalization]
  A --> S[Versioned assessment executor]
  A --> E[Evidence and provenance]
  I --> P[(PostgreSQL)]
  S --> P
  E --> P
  C[Import / review / publication CLI] --> P
```

OCR, or AI if the user has turned that on, assists extraction; the user confirms the label. The basic assessment is returned first. When the user opts in, the backend researches unfamiliar ingredients through trusted-source search and asks DeepSeek to write a personal explanation. Its claims and correction suggestions carry source references and remain AI-generated. No generative model determines scores. Camera-derived skin observations are rejected by the current API.

The backend does not store personal requests. PostgreSQL stores reusable formula knowledge, source excerpts, beta token hashes, and how many AI requests each key made; `docs/OPERATIONS.md` says how to delete a tester's records. SQLite holds the profile, assessment snapshots and unfinished lists on the device; beta access keys use platform secure storage. The profile is transmitted transiently for assessment and, with opt-in, to DeepSeek for personal explanation. Only names of ingredients go to Tavily search; label text that resembles no ingredient goes to neither service. Label photos stay on the phone unless the user turns on reading them with AI; then they pass through the backend to Anthropic and are not stored. Device-level operating-system backup policies are separate from app synchronization. On Android the app's data is excluded from backup and from a transfer to a new phone.

## Verify

```sh
./scripts/verify.sh
python3 scripts/smoke.py
cd mobile
flutter test integration_test/scan_flow_test.dart -d <device-id>
flutter test integration_test/photo_reading_test.dart -d <device-id>
flutter build apk --debug
flutter build ios --simulator --debug --no-codesign
```

Backend integration tests use a disposable PostgreSQL container. The native integration test needs a running local API and uses a separate `integration-rebound.db` on the simulator. It exercises live lookup, confirmation, conflict presentation, saving and database reopening. It does not validate physical-camera OCR or barcode accuracy.

The original local camera flows were exercised on the iOS 26.2 simulator and Android API 36 emulator. The new AI and beta paths have mocked-provider integration coverage; the prompts were also checked against the real DeepSeek model (see [docs/OPERATIONS.md](docs/OPERATIONS.md)). Physical-device capture, signed distribution, hosted operations, and scientific validation are release gates; automated checks do not substitute for them.

`photo_reading_test.dart` needs neither a server nor a camera: it draws a label in six positions and reads it with the app's own text reader. It passed on the iOS 18.6 simulator on 2026-12-25. Drawn labels are sharp, so this says nothing about real photos.

The pinned Google ML Kit has no iOS simulator version for Apple Silicon, so the app is built for Intel there. That works with Rosetta on an iOS 18 simulator.

The local Android 36.1 emulator image repeatedly crashed SurfaceFlinger before app installation. Verification used Android 36 with software rendering (`-gpu swiftshader_indirect`) after its initial boot completed; this does not establish Android 36.1 runtime compatibility.

## Data and scoring operations

See [reviewed-data/README.md](reviewed-data/README.md) for sources, imports, reviewer requirements, publication, and model rollback. The current pack has two manufacturer-source-checked formulas and 29,728 ingredient identities. Recognizing an ingredient's name is not evidence about its effect, and broad candidate acquisition does not imply verified product coverage.

See [docs/API.md](docs/API.md) for the request/result contract and [docs/OPERATIONS.md](docs/OPERATIONS.md) for backup, deployment boundaries, and the remaining release work. [docs/PRIVACY.md](docs/PRIVACY.md) and [docs/STORE.md](docs/STORE.md) are drafts of the privacy policy and store listings; the owner must complete and approve both.
