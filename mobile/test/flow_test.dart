import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:rebound_v2/api.dart';
import 'package:rebound_v2/app_state.dart';
import 'package:rebound_v2/beta_key.dart';
import 'package:rebound_v2/local_store.dart';
import 'package:rebound_v2/main.dart';
import 'package:rebound_v2/models.dart';
import 'package:rebound_v2/screens/home.dart';
import 'package:rebound_v2/screens/lookup.dart';
import 'package:rebound_v2/screens/result.dart';
import 'package:provider/provider.dart';

final fixture = <String, dynamic>{
  'id': 'snapshot-one',
  'assessedAt': '2026-09-22T12:00:00Z',
  'status': 'conditional',
  'overallScore': null,
  'profileHash': 'profile',
  'modelVersion': 'pending-review-v1',
  'evidenceVersion': 'sources-v1',
  'formula': {
    'formulaId': null,
    'name': 'Test formula',
    'brand': 'Test brand',
    'market': 'US',
    'category': 'serum',
    'useType': 'leave_on',
    'rawText': 'Water, Fragrance',
    'ingredients': [
      {'raw': 'Water'},
      {'raw': 'Fragrance'},
    ],
    'unresolved': [],
    'confirmed': true,
    'provenance': 'user_confirmed_text',
  },
  'goals': [
    {
      'goal': 'hydration',
      'status': 'insufficient_information',
      'score': null,
      'reason': 'Scientific review is pending.',
      'evidenceIds': [],
    },
  ],
  'findings': [
    {
      'kind': 'avoidance_conflict',
      'title': 'An ingredient you avoid is listed',
      'detail': '“Fragrance” is on this label, and you asked to avoid it.',
      'evidenceIds': [],
    },
  ],
};

/// A store whose next change is reported as failed, a moment later.
class _FailsOnce extends LocalStore {
  bool fail = true;
  _FailsOnce(super.db);
  Future<void> _failOnce() async {
    if (!fail) return;
    fail = false;
    await Future<void>.delayed(const Duration(milliseconds: 20));
    throw StateError('The disk is full');
  }

  @override
  Future<void> saveProfile(SkinProfile profile) async {
    await _failOnce();
    await super.saveProfile(profile);
  }

  @override
  Future<void> allowPhotos(bool allowed) async {
    await _failOnce();
    await super.allowPhotos(allowed);
  }
}

/// Like the API, which answers in UTF-8.
http.Response reply(Object body) =>
    http.Response.bytes(utf8.encode(jsonEncode(body)), 200);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  late LocalStore store;
  late AppState state;
  setUp(() async {
    store = await LocalStore.open(
      factory: databaseFactoryFfiNoIsolate,
      databasePath: inMemoryDatabasePath,
    );
    state = AppState(store);
    await state.load();
  });
  tearDown(() async {
    state.dispose();
    await store.close();
  });

  test('Android copies nothing to a backup or to another phone', () {
    const main = 'android/app/src/main';
    final manifest = File('$main/AndroidManifest.xml').readAsStringSync();
    expect(manifest, contains('android:allowBackup="false"'));
    expect(
      manifest,
      contains('android:dataExtractionRules="@xml/data_extraction_rules"'),
    );
    final rules = File(
      '$main/res/xml/data_extraction_rules.xml',
    ).readAsStringSync();
    for (final way in ['cloud-backup', 'device-transfer']) {
      final section = rules.split('<$way>')[1].split('</$way>')[0];
      for (final place in ['root', 'file', 'database', 'sharedpref']) {
        for (final domain in [place, 'device_$place']) {
          expect(section, contains('<exclude domain="$domain" path="." />'));
        }
      }
      expect(section, contains('<exclude domain="external" path="." />'));
      expect(section, isNot(contains('<include')));
    }
  });
  for (final version in [1, 2]) {
    test('what version $version stored is still there', () async {
      final folder = Directory.systemTemp.createTempSync('rebound-store');
      addTearDown(() => folder.deleteSync(recursive: true));
      final path = '${folder.path}/rebound.db';
      final old = await databaseFactoryFfiNoIsolate.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: version,
          onCreate: (db, _) async {
            await db.execute(
              'CREATE TABLE profile (id INTEGER PRIMARY KEY CHECK (id=1), body TEXT NOT NULL)',
            );
            await db.execute(
              'CREATE TABLE saved_assessments (id TEXT PRIMARY KEY, body TEXT NOT NULL, saved_at TEXT NOT NULL)',
            );
            if (version == 1) return;
            await db.execute(
              'CREATE TABLE drafts (product TEXT PRIMARY KEY, body TEXT NOT NULL)',
            );
          },
        ),
      );
      await old.insert('profile', {
        'id': 1,
        'body': '{"skinType":"dry","avoidIngredients":["Fragrance"]}',
      });
      await old.insert('saved_assessments', {
        'id': 'one',
        'body': jsonEncode(fixture),
        'saved_at': '2026-12-01T00:00:00Z',
      });
      await old.close();

      Future<void> opened(Future<void> Function(AppState) use) async {
        final store = await LocalStore.open(
          factory: databaseFactoryFfiNoIsolate,
          databasePath: path,
        );
        final app = AppState(store);
        await app.load();
        await use(app);
        app.dispose();
        await store.close();
      }

      await opened((app) async {
        expect(app.profile.avoidIngredients, ['Fragrance']);
        expect(app.saved.single.name, AssessmentResult(fixture).name);
        expect(app.sendsPhotos, isFalse, reason: 'nobody was asked');
        await app.allowPhotos(true);
        await app.keepDraft('', {'ingredientsText': 'Water'});
        await app.keepDraft('a', {'ingredientsText': 'Mica'});
        await app.keepDraft('', {'ingredientsText': 'Water, Mica'});
        await app.keepDraft('b', {'ingredientsText': 'Talc'});
        await app.keepDraft('b', null);
      });
      await opened((app) async {
        expect(app.drafts.keys, ['a', '']);
        expect(app.drafts['']?['ingredientsText'], 'Water, Mica');
        expect(app.sendsPhotos, isTrue);
        await app.clear();
        expect(app.drafts, isEmpty);
        expect(app.sendsPhotos, isFalse);
      });
      await opened((app) async {
        expect(app.drafts, isEmpty);
        expect(app.sendsPhotos, isFalse);
        await app.allowPhotos(true);
        await app.allowPhotos(false);
      });
      await opened((app) async => expect(app.sendsPhotos, isFalse));
    });
  }
  test(
    'local profile/history survive reload, and clearing removes both',
    () async {
      await state.updateProfile(
        const SkinProfile(
          skinType: 'dry',
          goals: ['hydration'],
          avoidIngredients: ['Fragrance'],
        ),
      );
      await state.save(AssessmentResult(fixture));
      await state.save(AssessmentResult(fixture));
      final fresh = AppState(store);
      await fresh.load();
      expect(fresh.profile.skinType, 'dry');
      expect(fresh.saved.length, 1);
      expect(fresh.saved.single.score, isNull);
      await fresh.clear();
      expect(await store.saved(), isEmpty);
      expect((await store.profile()).goals, isEmpty);
      fresh.dispose();
    },
  );
  test(
    'API preserves missing scores and never persists a profile remotely',
    () async {
      final api = ReboundApi(
        baseUrl: 'https://example.test/api/v1',
        client: MockClient((r) async {
          expect(r.url.path, '/api/v1/assessments');
          final body = jsonDecode(r.body) as Map;
          expect(body['profile']['skinType'], 'dry');
          expect(body.containsKey('userId'), false);
          return reply(fixture);
        }),
      );
      final result = await api.assess(
        {},
        const SkinProfile(
          skinType: 'dry',
          goals: ['hydration'],
          avoidIngredients: ['Parfum'],
        ),
      );
      expect(result.score, isNull);
      expect(result.hasConflict, true);
      expect(result.checkedFor, ['Parfum'], reason: 'as the user typed it');
      api.close();
    },
  );
  test('photos are not sent on an answer that is not stored', () async {
    final failing = AppState(_FailsOnce(store.db));
    addTearDown(failing.dispose);
    await expectLater(failing.allowPhotos(true), throwsStateError);
    expect(failing.sendsPhotos, isFalse);
    await failing.allowPhotos(true);
    expect(failing.sendsPhotos, isTrue);
  });
  test('a profile change that fails does not undo a newer one', () async {
    final failing = _FailsOnce(store.db);
    final changing = AppState(failing);
    final first = changing.updateProfile(const SkinProfile(skinType: 'dry'));
    await changing.updateProfile(
      changing.profile.copyWith(goals: const ['hydration']),
    );
    await expectLater(first, throwsStateError);
    expect(changing.profile.goals, ['hydration']);
    expect((await failing.profile()).toJson(), changing.profile.toJson());

    failing.fail = true;
    await expectLater(
      changing.updateProfile(const SkinProfile(skinType: 'oily')),
      throwsStateError,
    );
    expect(changing.profile.skinType, 'dry', reason: 'nothing newer to keep');
  });
  testWidgets('personal AI explanation saves its sources for offline reading', (
    tester,
  ) async {
    await state.updateProfile(
      const SkinProfile(skinType: 'dry', goals: ['hydration']),
    );
    final source = <String, dynamic>{
      'id': 'source-one',
      'title': 'Source title',
      'url': 'https://www.cir-safety.org/example',
      'excerpt': 'A short supporting excerpt.',
      'retrievedAt': '2026-09-23T00:00:00Z',
    };
    final api = ReboundApi(
      baseUrl: 'https://example.test/api/v1',
      betaToken: 'test-key',
      client: MockClient((request) async {
        expect(request.url.path, '/api/v1/assessments/explanation');
        expect(request.headers['Authorization'], 'Bearer test-key');
        final body = jsonDecode(request.body) as Map;
        expect(body['assessment']['profile']['skinType'], 'dry');
        return http.Response(
          jsonEncode({
            'status': 'available',
            'assessmentId': 'snapshot-one',
            'explanationId': 'explanation-one',
            'knowledgeRevision': 'knowledge-one',
            'summary': 'A sourced personal explanation.',
            'summarySourceIds': ['source-one'],
            'claims': [],
            'conflicts': [],
            'sources': [source],
            'uncovered': [],
            'model': 'deepseek-flash',
            'promptVersion': 'explanation-v1',
          }),
          200,
        );
      }),
    );
    final freshFixture = Json.from(jsonDecode(jsonEncode(fixture)) as Map);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: state),
          Provider.value(value: api),
        ],
        child: MaterialApp(
          home: ResultScreen(
            result: AssessmentResult(freshFixture),
            draft: const {
              'ingredientsText': 'Water, Fragrance',
              'category': 'serum',
              'useType': 'leave_on',
              'confirmed': true,
              'market': 'US',
            },
            requestProfile: state.profile,
            requestAi: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('A sourced personal explanation.'), findsOneWidget);
    await tester.tap(find.text('Save this result'));
    await tester.pumpAndSettle();
    expect(state.saved.single.id, 'explanation-one');
    expect(state.saved.single.explanation?['sources'], [source]);
    api.close();
  });
  testWidgets('explaining a saved result keeps its stored identity stable', (
    tester,
  ) async {
    await state.save(
      AssessmentResult(Json.from(jsonDecode(jsonEncode(fixture)) as Map)),
    );
    final api = ReboundApi(
      baseUrl: 'https://example.test/api/v1',
      client: MockClient((request) async {
        if (request.url.path == '/api/v1/assessments') {
          return reply(fixture);
        }
        expect(request.url.path, '/api/v1/assessments/explanation');
        return http.Response(
          jsonEncode({
            'status': 'available',
            'assessmentId': 'snapshot-one',
            'explanationId': 'new-explanation',
            'summary': 'A new explanation.',
            'summarySourceIds': [],
            'claims': [],
            'conflicts': [],
            'sources': [],
            'uncovered': [],
          }),
          200,
        );
      }),
    );
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: state),
          Provider.value(value: api),
        ],
        child: MaterialApp(
          home: ResultScreen(result: state.saved.single, saved: true),
        ),
      ),
    );
    await tester.scrollUntilVisible(
      find.text('Explain the ingredients'),
      400,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Explain the ingredients'));
    await tester.pumpAndSettle();
    expect(find.text('A new explanation.'), findsOneWidget);
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    expect(state.saved.single.id, 'snapshot-one');
    expect(state.saved.single.explanation?['explanationId'], 'new-explanation');
    expect(find.text('Save changes'), findsNothing);
    api.close();
  });
  testWidgets(
    'saved result is reassessed before explaining a changed profile',
    (tester) async {
      await state.save(
        AssessmentResult(Json.from(jsonDecode(jsonEncode(fixture)) as Map)),
      );
      await state.updateProfile(
        const SkinProfile(skinType: 'oily', goals: ['hydration']),
      );
      final routes = <String>[];
      final api = ReboundApi(
        baseUrl: 'https://example.test/api/v1',
        client: MockClient((request) async {
          routes.add(request.url.path);
          final body = jsonDecode(request.body) as Map;
          if (request.url.path == '/api/v1/assessments') {
            expect(body['profile']['skinType'], 'oily');
            final updated = Json.from(jsonDecode(jsonEncode(fixture)) as Map);
            updated['id'] = 'new-profile-assessment';
            return reply(updated);
          }
          expect(request.url.path, '/api/v1/assessments/explanation');
          expect(body['assessment']['profile']['skinType'], 'oily');
          return http.Response(
            jsonEncode({
              'status': 'available',
              'assessmentId': 'new-profile-assessment',
              'explanationId': 'new-profile-explanation',
              'summary': 'Explanation for the new profile.',
              'summarySourceIds': [],
              'claims': [],
              'conflicts': [],
              'sources': [],
              'uncovered': [],
            }),
            200,
          );
        }),
      );
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: state),
            Provider.value(value: api),
          ],
          child: MaterialApp(
            home: ResultScreen(result: state.saved.single, saved: true),
          ),
        ),
      );
      await tester.scrollUntilVisible(
        find.text('Explain the ingredients'),
        400,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Explain the ingredients'));
      await tester.pumpAndSettle();
      expect(routes, [
        '/api/v1/assessments',
        '/api/v1/assessments/explanation',
      ]);
      await tester.scrollUntilVisible(
        find.text('Explanation for the new profile.'),
        -300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Explanation for the new profile.'), findsOneWidget);
      expect(state.saved.single.id, 'snapshot-one');
      api.close();
    },
  );
  test('rate limits and connection failures remain actionable', () async {
    final limited = ReboundApi(
      baseUrl: 'https://example.test/api/v1',
      client: MockClient((_) async => http.Response('', 429)),
    );
    await expectLater(
      limited.catalog(),
      throwsA(
        isA<ApiFailure>().having(
          (e) => e.message,
          'message',
          contains('minute'),
        ),
      ),
    );
    limited.close();
    final offline = ReboundApi(
      baseUrl: 'https://example.test/api/v1',
      client: MockClient((_) async => throw http.ClientException('offline')),
    );
    await expectLater(
      offline.catalog(),
      throwsA(
        isA<ApiFailure>().having(
          (e) => e.message,
          'message',
          contains('offline'),
        ),
      ),
    );
    offline.close();
  });
  testWidgets('first launch permits ingredient input without onboarding', (
    tester,
  ) async {
    final api = ReboundApi(
      baseUrl: 'https://example.test/api/v1',
      client: MockClient((_) async => http.Response('[]', 200)),
    );
    await tester.pumpWidget(ReboundApp(state: state, api: api));
    await tester.pumpAndSettle();
    expect(find.text('Scan a barcode'), findsOneWidget);
    await tester.tap(find.text('Check an ingredient list'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ingredient-input')), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('See my result'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    final button = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'See my result'),
    );
    expect(button.onPressed, isNull);
    api.close();
  });
  testWidgets('result keeps conflict prominent and saves unavailable score', (
    tester,
  ) async {
    final api = ReboundApi(
      baseUrl: 'https://example.test/api/v1',
      client: MockClient((_) async => http.Response('{}', 200)),
    );
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: state),
          Provider.value(value: api),
        ],
        child: MaterialApp(
          home: ResultScreen(result: AssessmentResult(fixture)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Has an ingredient you avoid'), findsOneWidget);
    expect(find.textContaining('score'), findsNothing);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save this result'));
    for (var attempt = 0; attempt < 50 && state.saved.isEmpty; attempt++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(state.saved.single.score, isNull);
    api.close();
  });
  testWidgets('large text on small screen does not overflow landing page', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.7;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      tester.platformDispatcher.clearTextScaleFactorTestValue();
    });
    final api = ReboundApi(
      baseUrl: 'https://example.test/api/v1',
      client: MockClient((_) async => http.Response('[]', 200)),
    );
    await tester.pumpWidget(ReboundApp(state: state, api: api));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    api.close();
  });
  testWidgets('skin tab reflects profile saved from another route', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = ReboundApi(
      baseUrl: 'https://example.test/api/v1',
      client: MockClient((_) async => http.Response('[]', 200)),
    );
    await tester.pumpWidget(ReboundApp(state: state, api: api));
    await tester.pumpAndSettle();
    // Simulate the notification following a profile save on the result route.
    state.profile = const SkinProfile(skinType: 'dry', goals: ['hydration']);
    state.notifyListeners();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Your skin').last);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Dry'))
          .selected,
      isTrue,
    );
    expect(
      tester
          .widget<FilterChip>(find.widgetWithText(FilterChip, 'Hydration'))
          .selected,
      isTrue,
    );
    api.close();
  });
  testWidgets('home boundary drags clamp instead of stretching content', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final api = ReboundApi(
      baseUrl: 'https://example.test/api/v1',
      client: MockClient((_) async => http.Response('[]', 200)),
    );
    await tester.pumpWidget(ReboundApp(state: state, api: api));
    await tester.pumpAndSettle();
    final scrollable = find.descendant(
      of: find.byType(ScanHome),
      matching: find.byType(Scrollable),
    );
    final position = tester.state<ScrollableState>(scrollable).position;
    final gesture = await tester.startGesture(tester.getCenter(scrollable));
    await gesture.moveBy(const Offset(0, 240));
    await tester.pump();
    expect(position.pixels, 0, reason: 'held top drag keeps the list in range');
    expect(find.byType(StretchingOverscrollIndicator), findsNothing);
    await gesture.up();
    await tester.pumpAndSettle();
    await tester.drag(scrollable, const Offset(0, -200));
    await tester.pumpAndSettle();
    expect(position.pixels, greaterThan(0), reason: 'normal scrolling remains');
    api.close();
  });

  testWidgets('a valid beta key replaces a rejected one and is remembered', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    // Tall enough to build the whole shelf, so finders see the prompt.
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final key = 'k' * 43;
    final api = ReboundApi(
      baseUrl: 'https://example.test/api/v1',
      client: MockClient(
        (request) async => request.headers['Authorization'] == 'Bearer $key'
            ? http.Response('[{"name":"Shelf item","brand":"Brand"}]', 200)
            : http.Response('', 401),
      ),
    );
    await tester.pumpWidget(ReboundApp(state: state, api: api));
    await tester.pumpAndSettle();
    // The dialog stays open until a key works.
    await tester.tap(find.text('Enter invitation key'));
    await tester.pumpAndSettle();
    Future<void> enter(String text) async {
      await tester.enterText(find.byType(TextField), text);
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
    }

    expect(find.text('Check an ingredient list'), findsNothing);
    await enter('too short');
    expect(
      find.textContaining('doesn\'t look like an invitation key'),
      findsOne,
    );
    await enter('x' * 43);
    expect(api.betaToken, isNull);
    expect(await BetaKey.read(), isNull);
    await enter(key);
    expect(find.text('Shelf item'), findsOne);
    expect(await BetaKey.read(), key);
    api.close();
  });
  testWidgets('a key that stops working can be replaced without a restart', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var active = 'a' * 43;
    final api = ReboundApi(
      baseUrl: 'https://example.test/api/v1',
      betaToken: active,
      client: MockClient(
        (request) async => request.headers['Authorization'] == 'Bearer $active'
            ? http.Response('[{"name":"Shelf item","brand":"Brand"}]', 200)
            : http.Response('', 401),
      ),
    );
    await tester.pumpWidget(ReboundApp(state: state, api: api));
    await tester.pumpAndSettle();
    expect(find.text('Shelf item'), findsOne);

    active = 'b' * 43;
    Navigator.of(tester.element(find.byType(HomeScreen))).push(
      MaterialPageRoute<void>(
        builder: (_) => const LookupScreen(barcode: '8809416470009'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('first screen'), findsOne);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Enter invitation key'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), active);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('Enter invitation key'), findsNothing);
    expect(find.text('Shelf item'), findsOne);
    api.close();
  });
  testWidgets('saving during an outage keeps evidence fetched earlier', (
    tester,
  ) async {
    final snapshot = Json.from(jsonDecode(jsonEncode(fixture)) as Map);
    (snapshot['findings'] as List).first['evidenceIds'] = ['known', 'missing'];
    snapshot['evidenceDetails'] = {
      'known': {'title': 'Fetched earlier'},
    };
    final api = ReboundApi(
      baseUrl: 'https://example.test/api/v1',
      client: MockClient((_) async => http.Response('', 503)),
    );
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: state),
          Provider.value(value: api),
        ],
        child: MaterialApp(
          home: ResultScreen(result: AssessmentResult(snapshot)),
        ),
      ),
    );
    await tester.tap(find.text('Save this result'));
    await tester.pumpAndSettle();
    expect(state.saved.single.evidenceDetails, {
      'known': {'title': 'Fetched earlier'},
    });
    api.close();
  });

  testWidgets('catalog and barcode lookup recover when retried', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var online = false;
    const product =
        '{"name":"Shelf item","brand":"Brand","retrievedAt":"2026-09-22"}';
    final api = ReboundApi(
      baseUrl: 'https://example.test/api/v1',
      client: MockClient(
        (request) async => !online
            ? http.Response('', 503)
            : http.Response(
                request.url.path.endsWith('/lookup')
                    ? '{"candidates":[$product]}'
                    : '[$product]',
                200,
              ),
      ),
    );
    await tester.pumpWidget(ReboundApp(state: state, api: api));
    await tester.pumpAndSettle();
    expect(find.text('Enter invitation key'), findsNothing);
    online = true;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('Shelf item'), findsOne);

    online = false;
    Navigator.of(tester.element(find.byType(HomeScreen))).push(
      MaterialPageRoute<void>(
        builder: (_) => const LookupScreen(barcode: '8809416470009'),
      ),
    );
    await tester.pumpAndSettle();
    online = true;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('Shelf item'), findsOne);
    api.close();
  });
}
