import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:rebound_v2/api.dart';
import 'package:rebound_v2/app_state.dart';
import 'package:rebound_v2/local_store.dart';
import 'package:rebound_v2/main.dart';
import 'package:rebound_v2/models.dart';
import 'package:rebound_v2/screens/about.dart';
import 'package:rebound_v2/screens/compare.dart';
import 'package:rebound_v2/screens/formula.dart';
import 'package:rebound_v2/screens/profile.dart';
import 'package:rebound_v2/screens/result.dart';
import 'package:rebound_v2/screens/saved.dart';
import 'package:rebound_v2/theme.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// A result for [names], in which every name in [avoided] is a conflict.
Json assessed(
  String id,
  List<String> names, {
  List<String> avoided = const [],
  List<String> avoids = const ['Fragrance'],
  String name = 'Cream',
}) => {
  'id': id,
  'assessedAt': '2026-09-22T12:00:00Z',
  'status': 'insufficient_information',
  'overallScore': null,
  'profile': {
    'avoidIngredients': [for (final name in avoids) name.toLowerCase()],
  },
  'checkedFor': avoids,
  'formula': {
    'formulaId': null,
    'name': name,
    'brand': '',
    'rawText': names.join(', '),
    'category': 'serum',
    'useType': 'leave_on',
    'confirmed': true,
    'market': 'US',
    'ingredients': [
      for (final raw in names)
        {'raw': raw, 'ingredientId': raw.toLowerCase(), 'name': raw},
    ],
    'unresolved': <String>[],
  },
  'goals': <Json>[],
  'findings': [
    for (final raw in avoided)
      {
        'kind': 'avoidance_conflict',
        'title': 'Listed',
        'detail': '“$raw” is on this label, and you asked to avoid it.',
        'ingredientId': raw.toLowerCase(),
        'evidenceIds': <String>[],
      },
  ],
};

/// A phone that takes a moment to store the profile.
class _SlowState extends AppState {
  _SlowState(super.store);
  @override
  Future<void> updateProfile(SkinProfile value) async {
    await super.updateProfile(value);
    await Future<void>.delayed(const Duration(milliseconds: 150));
  }
}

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

  ReboundApi api(Object? Function(String path, http.Request request) respond) {
    final api = ReboundApi(
      baseUrl: 'https://example.test/api/v1',
      client: MockClient((request) async {
        final body = respond(
          request.url.path.replaceFirst('/api/v1', ''),
          request,
        );
        return body == null
            ? http.Response('', 503)
            : http.Response.bytes(utf8.encode(jsonEncode(body)), 200);
      }),
    );
    addTearDown(api.close);
    return api;
  }

  Future<void> show(
    WidgetTester tester,
    Widget home, {
    ReboundApi? service,
    Size size = const Size(800, 3000),
    Brightness brightness = Brightness.light,
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: state),
          Provider.value(value: service ?? api((_, _) => null)),
        ],
        child: MaterialApp(
          key: UniqueKey(),
          theme: reboundTheme(brightness),
          home: home,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> avoids(List<String> names) =>
      state.updateProfile(SkinProfile(avoidIngredients: names));

  const profileTab = Scaffold(body: ProfileScreen(embedded: true));
  final avoidField = find.byKey(const Key('avoid-input'));

  testWidgets('profile changes are stored as they are made', (tester) async {
    await show(tester, profileTab);
    await tester.tap(find.widgetWithText(ActionChip, 'Fragrance'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'Dry'));
    await tester.tap(find.widgetWithText(FilterChip, 'Texture'));
    await tester.tap(find.widgetWithText(FilterChip, 'Hydration'));
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    // Names can be pasted together, with commas inside a name left alone.
    await tester.enterText(avoidField, 'Retinol, 1,2-Hexanediol, fragrance');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    final stored = await store.profile();
    expect(stored.skinType, 'dry');
    expect(stored.goals, ['hydration', 'texture']);
    expect(stored.observations.single['value'], 'frequent');
    expect(stored.avoidIngredients, ['Fragrance', 'Retinol', '1,2-Hexanediol']);
    expect(find.widgetWithText(ActionChip, 'Fragrance'), findsNothing);

    await tester.tap(find.byTooltip('Stop avoiding Fragrance'));
    await tester.pumpAndSettle();
    expect(
      (await store.profile()).avoidIngredients,
      isNot(contains('Fragrance')),
    );
  });

  testWidgets('names the API cannot accept are refused and left to correct', (
    tester,
  ) async {
    await show(tester, profileTab);
    for (final invalid in [
      List.generate(41, (index) => 'Ingredient $index').join('\n'),
      'A' * 101,
    ]) {
      await tester.enterText(avoidField, invalid);
      await tester.tap(find.byTooltip('Add'));
      await tester.pumpAndSettle();
      expect(find.textContaining('You can list up to 40'), findsOne);
      expect(state.profile.avoidIngredients, isEmpty);
      expect(tester.widget<TextField>(avoidField).controller!.text, isNotEmpty);
    }
  });

  testWidgets('names are suggested for the latest text only', (tester) async {
    final queries = <String>[];
    await show(
      tester,
      profileTab,
      service: api((path, request) {
        final typed = request.url.queryParameters['query']!;
        queries.add(typed);
        return typed == 'gone' ? null : ['${typed}ol'];
      }),
    );
    await tester.enterText(avoidField, 'reti');
    await tester.pump(const Duration(milliseconds: 100));
    await tester.enterText(avoidField, 'retin');
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(queries, ['retin']);
    await tester.tap(find.widgetWithText(ActionChip, 'retinol'));
    await tester.pumpAndSettle();
    expect(state.profile.avoidIngredients, ['retinol']);
    expect(tester.widget<TextField>(avoidField).controller!.text, isEmpty);

    // Without suggestions, a name can still be added as typed.
    await tester.enterText(avoidField, 'gone');
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.byType(SnackBar), findsNothing);
    await tester.tap(find.byTooltip('Add'));
    await tester.pumpAndSettle();
    expect(state.profile.avoidIngredients, ['retinol', 'gone']);
  });

  testWidgets('a name that is only typed is added when the page is left', (
    tester,
  ) async {
    await avoids(['Parabens']);
    final checked = <Object?>[];
    await show(
      tester,
      ResultScreen(
        result: AssessmentResult(
          assessed('one', ['Water', 'Fragrance'], avoids: ['Parabens']),
        ),
      ),
      service: api((path, request) {
        if (path != '/assessments') return <String>[];
        final body = jsonDecode(request.body) as Map;
        checked.add(body['profile']['avoidIngredients']);
        return assessed('two', ['Water', 'Fragrance'], avoided: ['Fragrance']);
      }),
    );
    for (final leave in [
      () => tester.tap(find.text('Done')),
      () => tester.pageBack(),
    ]) {
      await avoids(['Parabens']);
      checked.clear();
      await tester.tap(find.text('Change my skin profile'));
      await tester.pumpAndSettle();
      await tester.enterText(avoidField, 'Fragrance');
      await tester.pump();
      await leave();
      await tester.pumpAndSettle();
      expect(find.byType(ProfileScreen), findsNothing);
      expect(checked, [
        ['Parabens', 'Fragrance'],
      ]);
      expect((await store.profile()).avoidIngredients, [
        'Parabens',
        'Fragrance',
      ]);
      expect(find.text('Has an ingredient you avoid'), findsOne);
    }
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(state.profile.avoidIngredients, ['Parabens']);
  });

  testWidgets('a second tap on Done does not close the result as well', (
    tester,
  ) async {
    await avoids(['Parabens']);
    final slow = _SlowState(store);
    addTearDown(slow.dispose);
    await slow.load();
    final fast = state;
    state = slow;
    addTearDown(() => state = fast);
    final result = AssessmentResult(
      assessed('one', ['Water'], avoids: ['Parabens']),
    );
    await show(tester, const SizedBox(), service: api((_, _) => <String>[]));
    Navigator.of(tester.element(find.byType(SizedBox).first)).push(
      MaterialPageRoute<void>(builder: (_) => ResultScreen(result: result)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Change my skin profile'));
    await tester.pumpAndSettle();
    await tester.enterText(avoidField, 'Fragrance');
    await tester.pump();
    await tester.tap(find.text('Done'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.byType(ProfileScreen), findsNothing);
    expect(find.byType(ResultScreen), findsOne);
  });

  testWidgets('a name that is only typed is added when the tab is left', (
    tester,
  ) async {
    await tester.pumpWidget(
      ReboundApp(state: state, api: api((_, _) => <Object>[])),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Your skin'));
    await tester.pumpAndSettle();
    await tester.enterText(avoidField, 'A' * 101);
    await tester.tap(find.text('Saved'));
    await tester.pumpAndSettle();
    expect(find.textContaining('You can list up to 40'), findsOne);
    expect(avoidField.hitTestable(), findsOne, reason: 'to correct it');

    await tester.enterText(avoidField, 'Fragrance');
    await tester.tap(find.text('Saved'));
    await tester.pumpAndSettle();
    expect(avoidField.hitTestable(), findsNothing);
    expect(state.profile.avoidIngredients, ['Fragrance']);
    expect(find.textContaining('Fragrance was added'), findsOne);
  });

  testWidgets('deleting everything asks first', (tester) async {
    await state.updateProfile(const SkinProfile(skinType: 'dry'));
    await state.save(AssessmentResult(assessed('one', ['Water'])));
    await show(tester, profileTab);
    final delete = find.text('Delete my profile and saved products');
    await tester.tap(delete);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Keep'));
    await tester.pumpAndSettle();
    expect(state.saved, hasLength(1));
    await tester.enterText(avoidField, 'Retinol');
    await tester.tap(delete);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(state.saved, isEmpty);
    expect(
      tester.widget<TextField>(avoidField).controller!.text,
      isEmpty,
      reason: 'leaving the page would store it',
    );
    expect((await store.profile()).skinType, 'unknown');
  });

  testWidgets('tapping an ingredient avoids it and checks the label again', (
    tester,
  ) async {
    await avoids(['Fragrance']);
    await show(
      tester,
      ResultScreen(
        result: AssessmentResult(assessed('one', ['Water', 'Retinol'])),
      ),
      service: api((path, request) {
        expect(path, '/assessments');
        final body = jsonDecode(request.body) as Map;
        expect(body['profile']['avoidIngredients'], ['Fragrance', 'Retinol']);
        return assessed('two', ['Water', 'Retinol'], avoided: ['Retinol']);
      }),
    );
    expect(find.text('Nothing you avoid is listed'), findsOne);
    await tester.tap(find.text('Retinol'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Avoid it'));
    await tester.pumpAndSettle();
    expect(find.text('Has an ingredient you avoid'), findsOne);
    expect(find.text('You avoid this'), findsOne);
    expect(state.profile.avoidIngredients, ['Fragrance', 'Retinol']);
  });

  testWidgets('a failed check keeps the result that is shown', (tester) async {
    await avoids(['Fragrance']);
    await show(
      tester,
      ResultScreen(
        result: AssessmentResult(assessed('one', ['Water'])),
        saved: true,
      ),
    );
    await tester.tap(find.text('Check again with my current profile'));
    await tester.pumpAndSettle();
    expect(find.textContaining('isn\'t available right now'), findsOne);
    expect(find.text('Nothing you avoid is listed'), findsOne);
    expect(find.text('Save changes'), findsNothing);
  });

  /// Shows the saved products while the user avoids [names].
  Future<void> openShelfFor(
    WidgetTester tester,
    List<String> names, {
    ReboundApi? service,
  }) async {
    await avoids(names);
    await show(tester, const Scaffold(body: SavedScreen()), service: service);
  }

  testWidgets('no saved product stays clear after the avoid list changes', (
    tester,
  ) async {
    await state.save(
      AssessmentResult(
        assessed('one', ['Water', 'Dimethicone'], avoids: ['Parabens']),
      ),
    );
    await openShelfFor(tester, ['Parabens']);
    expect(find.textContaining('Nothing you avoid is listed'), findsOne);

    await openShelfFor(
      tester,
      ['Parabens', 'Silicones'],
      service: api((path, request) {
        final body = jsonDecode(request.body) as Map;
        expect(body['profile']['avoidIngredients'], ['Parabens', 'Silicones']);
        return assessed(
          'two',
          ['Water', 'Dimethicone'],
          avoids: ['Parabens', 'Silicones'],
          avoided: ['Dimethicone'],
        );
      }),
    );
    expect(find.textContaining('Nothing you avoid'), findsNothing);
    expect(find.textContaining('Your list has changed'), findsOne);

    await tester.tap(find.text('Cream'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Nothing you avoid'), findsNothing);
    expect(find.textContaining('Your list has changed'), findsOne);
    await tester.tap(find.text('Check again'));
    await tester.pumpAndSettle();
    expect(find.text('Has an ingredient you avoid'), findsOne);
    expect(find.textContaining('Your list has changed'), findsNothing);
  });

  testWidgets('a name added to the avoid list is found without a connection', (
    tester,
  ) async {
    await state.save(
      AssessmentResult(
        assessed('one', ['Water', 'Fragrance'], avoids: ['Parabens']),
      ),
    );
    await openShelfFor(tester, ['Parabens', 'fragrance']);
    expect(find.textContaining('Has an ingredient you avoid'), findsOne);
    await tester.tap(find.text('Cream'));
    await tester.pumpAndSettle();
    expect(find.text('Has an ingredient you avoid'), findsOne);
    expect(find.text('You avoid this'), findsOne);
    await tester.tap(find.text('Check again'));
    await tester.pumpAndSettle();
    expect(find.textContaining('isn\'t available right now'), findsOne);
    expect(find.text('Has an ingredient you avoid'), findsOne);
  });

  testWidgets('avoiding an ingredient while offline withdraws the all-clear', (
    tester,
  ) async {
    await avoids(['Parabens']);
    await show(
      tester,
      ResultScreen(
        result: AssessmentResult(
          assessed('one', ['Water', 'Retinol'], avoids: ['Parabens']),
        ),
      ),
    );
    expect(find.text('Nothing you avoid is listed'), findsOne);
    await tester.tap(find.text('Retinol'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Avoid it'));
    await tester.pumpAndSettle(const Duration(seconds: 6));
    expect(find.text('Nothing you avoid is listed'), findsNothing);
    expect(find.text('Has an ingredient you avoid'), findsOne);
  });

  testWidgets('compared products are judged by the avoid list of today', (
    tester,
  ) async {
    await avoids(['Parabens', 'Mica']);
    await show(
      tester,
      CompareScreen(
        results: [
          for (final names in [
            ['Water', 'Mica'],
            ['Water', 'Talc'],
          ])
            AssessmentResult(
              assessed(
                names.last,
                names,
                avoids: ['Parabens'],
                name: names.last,
              ),
            ),
        ],
      ),
    );
    expect(find.textContaining('Nothing you avoid'), findsNothing);
    expect(find.textContaining('Has an ingredient you avoid'), findsOne);
    // An older result cannot tell whether a name was only written differently.
    expect(find.textContaining('may have changed since these'), findsOne);
  });

  /// A saved product with the explanation "Old summary."
  Future<void> openExplained(
    WidgetTester tester,
    Object? Function(String path, Json body) respond,
  ) async {
    await avoids(['Parabens']);
    await state.save(
      AssessmentResult({
        ...assessed('one', ['Water', 'Retinol'], avoids: ['Parabens']),
        'explanation': {
          'status': 'available',
          'assessmentId': 'one',
          'explanationId': 'old',
          'summary': 'Old summary.',
        },
      }),
    );
    await show(
      tester,
      ResultScreen(result: state.saved.single, saved: true),
      service: api(
        (path, request) =>
            respond(path, Json.from(jsonDecode(request.body) as Map)),
      ),
    );
  }

  testWidgets('checking again sends nothing to AI until it is asked for', (
    tester,
  ) async {
    final requests = <String>[];
    await openExplained(tester, (path, body) {
      requests.add(path);
      if (path == '/assessments') return assessed('two', ['Water', 'Retinol']);
      expect(body['assessment']['profile']['avoidIngredients'], [
        'Parabens',
        'Retinol',
      ]);
      return {
        'status': 'available',
        'assessmentId': 'two',
        'explanationId': 'new',
        'summary': 'New summary.',
      };
    });
    expect(find.text(aiDisclosure), findsNothing);
    await tester.tap(find.text('Retinol'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Avoid it'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Check again with my current profile'));
    await tester.pumpAndSettle();
    expect(requests, ['/assessments', '/assessments']);
    expect(find.text(aiDisclosure), findsOne);

    requests.clear();
    await tester.tap(find.text('Explain the ingredients'));
    await tester.pumpAndSettle();
    expect(requests, ['/assessments/explanation']);
    expect(find.text('New summary.'), findsOne);
    expect(find.text('Old summary.'), findsNothing);
    expect(find.text(aiDisclosure), findsNothing);
  });

  testWidgets('an explanation is kept until there is a new one', (
    tester,
  ) async {
    await openExplained(
      tester,
      (path, _) => path == '/assessments'
          ? assessed('two', ['Water', 'Retinol'], avoids: ['Parabens'])
          : {'status': 'unavailable', 'assessmentId': 'two', 'summary': 'No.'},
    );
    expect(find.textContaining('earlier check'), findsNothing);
    await tester.tap(find.text('Check again with my current profile'));
    await tester.pumpAndSettle();
    expect(find.text('Old summary.'), findsOne);
    expect(find.textContaining('earlier check'), findsOne);
    await tester.tap(find.text('Explain the ingredients'));
    await tester.pumpAndSettle();
    expect(find.text('No.'), findsOne);
    expect(find.text('Old summary.'), findsOne);

    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    await show(tester, ResultScreen(result: state.saved.single, saved: true));
    expect(find.text('Old summary.'), findsOne);
    expect(find.textContaining('earlier check'), findsOne);
    expect(find.text(aiDisclosure), findsOne);
  });

  testWidgets('checking again keeps a warning that only AI has given', (
    tester,
  ) async {
    const warning = '“Parfm” may be a misspelling of “Parfum”…';
    final checked = assessed('one', ['Water', 'Parfm'], avoids: ['Parfum']);
    await avoids(['Parfum']);
    await show(
      tester,
      ResultScreen(
        result: AssessmentResult({
          ...checked,
          'explanation': {
            'status': 'available',
            'summary': 'Old summary.',
            'conflicts': [warning],
          },
        }),
        saved: true,
      ),
      service: api((_, _) => checked),
    );
    await tester.tap(find.text('Check again with my current profile'));
    await tester.pumpAndSettle();
    expect(find.text('Save changes'), findsOne);
    expect(find.text('May have something you avoid'), findsOne);
    expect(find.text(warning), findsOne);
  });

  testWidgets('an explanation for another avoid list is marked as such', (
    tester,
  ) async {
    await openExplained(tester, (_, _) => null);
    await avoids(['Parabens', 'Mica']);
    await tester.pumpAndSettle();
    expect(find.text('Old summary.'), findsOne);
    expect(find.textContaining('earlier check'), findsOne);
    expect(find.text(aiDisclosure), findsOne);
  });

  testWidgets('a label that is renamed after a new check can be explained', (
    tester,
  ) async {
    // The API's ID depends on the name that it is given.
    Json assess(Json draft) => assessed('id of ${draft['labelName']}', [
      'Water',
      'Retinol',
    ], name: 'Your product');
    await show(
      tester,
      ResultScreen(
        result: AssessmentResult(assess({'labelName': ''})),
        draft: const {'labelName': '', 'ingredientsText': 'Water, Retinol'},
      ),
      service: api((path, request) {
        final body = jsonDecode(request.body) as Map;
        return path == '/assessments'
            ? assess(Json.from(body['formula'] as Map))
            : {
                'status': 'available',
                'assessmentId':
                    'id of ${body['assessment']['formula']['labelName']}',
                'explanationId': 'new',
                'summary': 'New summary.',
              };
      }),
    );
    await tester.tap(find.text('Retinol'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Avoid it'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Change the name'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Night cream');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Explain the ingredients'));
    await tester.pumpAndSettle();
    expect(find.text('New summary.'), findsOne);
  });

  testWidgets('a photographed label is named once and saved once', (
    tester,
  ) async {
    await show(
      tester,
      ResultScreen(
        result: AssessmentResult(
          assessed('one', ['Water'], name: 'Your product'),
        ),
        draft: const {'labelName': '', 'ingredientsText': 'Water'},
      ),
      service: api(
        (path, _) => {
          'status': 'available',
          'assessmentId': 'one',
          'explanationId': 'explained',
          'summary': 'Water is water.',
        },
      ),
    );
    await tester.tap(find.text('Save this result'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), ' Night cream ');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(state.saved.single.name, 'Night cream');

    // The explanation changes the result, but it is still the same product.
    await tester.tap(find.text('Explain the ingredients'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(state.saved.single.name, 'Night cream');
    expect(state.saved.single.explanation?['summary'], 'Water is water.');
  });

  testWidgets('products with the same ingredients are saved side by side', (
    tester,
  ) async {
    // The API gives equal, unnamed labels the same ID.
    Future<void> saveAs(String name) async {
      await show(
        tester,
        ResultScreen(
          result: AssessmentResult(
            assessed('one', ['Water'], name: 'Your product'),
          ),
          draft: const {'labelName': '', 'ingredientsText': 'Water'},
        ),
      );
      await tester.tap(find.text('Save this result'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), name);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
    }

    for (final name in ['Brand A', 'Brand B', 'Brand C', 'Brand B']) {
      await saveAs(name);
    }
    expect(
      [for (final result in state.saved) result.name],
      ['Brand B', 'Brand C', 'Brand A'],
    );
  });

  testWidgets('claims are grouped by ingredient with only their sources', (
    tester,
  ) async {
    Json claim(String ingredient, String text, String source) => {
      'ingredient': ingredient,
      'text': text,
      'sourceIds': [source],
    };
    await show(
      tester,
      ResultScreen(
        result: AssessmentResult({
          ...assessed('one', ['Retinol', 'Glycerin']),
          'explanation': {
            'status': 'available',
            'summary': 'Two ingredients.',
            'claims': [
              claim('Retinol', 'Retinol fact one.', 'a'),
              claim('Glycerin', 'Glycerin fact.', 'b'),
              claim('Retinol', 'Retinol fact two.', 'a'),
            ],
            'uncovered': ['Mica'],
            'sources': [
              for (final id in ['a', 'b'])
                {
                  'id': id,
                  'title': 'Study $id',
                  'url': 'https://example.test/$id',
                  'excerpt': 'Text $id',
                },
            ],
          },
        }),
      ),
    );
    // Once as a heading over its facts, and once in the ingredient list.
    expect(find.text('Retinol'), findsNWidgets(2));
    expect(find.text('Not explained: Mica.'), findsOne);
    await tester.tap(find.text('1 source').first);
    await tester.pumpAndSettle();
    expect(find.text('Study a'), findsOne);
    expect(find.text('Study b'), findsNothing);
  });

  testWidgets('a long label shows what needs attention before it is opened', (
    tester,
  ) async {
    final names = [for (var i = 1; i <= 30; i++) 'Name $i'];
    await avoids(['Name 27']);
    await show(
      tester,
      ResultScreen(
        result: AssessmentResult(
          assessed('one', names, avoids: ['Name 27'], avoided: ['Name 27']),
        ),
      ),
    );
    expect(find.text('Name 27'), findsOne);
    expect(find.text('Name 26'), findsNothing);
    await tester.tap(find.text('Show all 30'));
    await tester.pumpAndSettle();
    expect(find.text('Name 26'), findsOne);
  });

  Future<void> openShelf(WidgetTester tester) async {
    await tester.pumpWidget(
      ReboundApp(state: state, api: api((_, _) => <Object>[])),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Saved'));
    await tester.pumpAndSettle();
  }

  testWidgets('a removed product can be put back where it was', (tester) async {
    for (final id in ['one', 'two', 'three']) {
      await state.save(AssessmentResult(assessed(id, ['Water'], name: id)));
    }
    final order = [for (final result in state.saved) result.id];
    await openShelf(tester);
    await tester.tap(find.byTooltip('Remove two'));
    await tester.pumpAndSettle();
    expect(state.saved, hasLength(2));
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect([for (final result in state.saved) result.id], order);
  });

  testWidgets('two saved products are compared by ingredient identity', (
    tester,
  ) async {
    final cream = assessed('one', ['Aqua', 'Retinol'], name: 'Cream');
    (cream['formula']['ingredients'] as List).first['ingredientId'] = 'water';
    await state.save(AssessmentResult(cream));
    await state.save(
      AssessmentResult(assessed('two', ['Water', 'Mica'], name: 'Serum')),
    );
    await openShelf(tester);
    await tester.tap(find.text('Compare two products'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cream'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Serum'));
    await tester.pumpAndSettle();
    expect(find.byType(CompareScreen), findsOne);
    expect(find.text('Aqua'), findsOne);
    expect(find.text('Only in Cream'), findsOne);
    expect(find.text('Retinol'), findsOne);
    expect(find.text('Mica'), findsOne);
    expect(find.textContaining('check it again'), findsNothing);
  });

  test('every tone is readable in both themes', () {
    double contrast(Color a, Color b) {
      final [dark, light] = [a.computeLuminance(), b.computeLuminance()]
        ..sort();
      return (light + 0.05) / (dark + 0.05);
    }

    for (final brightness in Brightness.values) {
      final theme = reboundTheme(brightness);
      final tones = theme.extension<ReboundTones>()!;
      for (final tone in [
        tones.avoid,
        tones.check,
        tones.clear,
        tones.neutral,
      ]) {
        expect(contrast(tone.text, tone.surface), greaterThan(4.5));
      }
      for (final surface in [
        theme.scaffoldBackgroundColor,
        theme.cardTheme.color!,
      ]) {
        expect(contrast(tones.mutedText, surface), greaterThan(4.5));
        expect(contrast(tones.avoid.text, surface), greaterThan(4.5));
        expect(contrast(tones.check.text, surface), greaterThan(4.5));
        expect(contrast(theme.colorScheme.primary, surface), greaterThan(4.5));
      }
    }
  });

  testWidgets('a problem can be reported when there is an address for it', (
    tester,
  ) async {
    final launched = <String>[];
    var opens = true;
    const launcher = MethodChannel('plugins.flutter.io/url_launcher');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(launcher, (call) async {
      if (opens) launched.add((call.arguments as Map)['url'] as String);
      return opens;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(launcher, null));

    final report = find.text('Report a problem');
    await show(tester, const AboutScreen());
    expect(report, findsNothing);
    for (final address in [
      'mailto:help@example.com',
      'https://example.com/help',
    ]) {
      await show(tester, AboutScreen(support: address));
      await tester.tap(report);
      await tester.pumpAndSettle();
      expect(launched.removeLast(), address);
    }

    // A phone without an email app still shows where to write.
    opens = false;
    await show(tester, const AboutScreen(support: 'mailto:help@example.com'));
    await tester.tap(report);
    await tester.pumpAndSettle();
    expect(find.textContaining('help@example.com'), findsOne);
  });

  final long = AssessmentResult(
    assessed(
      'one',
      ['Water', 'Acrylates/C10-30 Alkyl Acrylate Crosspolymer', 'Fragrance'],
      avoided: ['Fragrance'],
    ),
  );
  const readByAi = <String, dynamic>{
    'ingredientsText': 'Water, Acrylates/C10-30 Alkyl Acrylate Cross[?]',
    'category': 'serum',
    'useType': 'leave_on',
    'fromPhoto': true,
    'photoText': null,
    'outside': <String, String>{},
    'readByAi': true,
    'unsure': ['Acrylates/C10-30 Alkyl Acrylate Cross[?]'],
    'cutOff': true,
  };
  final screens = <String, Widget>{
    'formula': const FormulaScreen(),
    'formula read by AI': const FormulaScreen(),
    'result': ResultScreen(result: long),
    'saved result': ResultScreen(result: long, saved: true),
    'compare': CompareScreen(results: [long, long]),
    'profile': const ProfileScreen(),
    'about': const AboutScreen(support: 'mailto:help@example.com'),
  };
  for (final MapEntry(key: name, value: screen) in screens.entries) {
    testWidgets('$name fits a small phone with double-size text', (
      tester,
    ) async {
      final ai = name == 'formula read by AI';
      if (ai) state.drafts[''] = readByAi;
      for (final brightness in Brightness.values) {
        await show(
          tester,
          screen,
          service: api(
            (path, _) =>
                ai && path == '/labels/read' ? {'available': true} : null,
          ),
          size: const Size(320, 6000),
          brightness: brightness,
          textScale: 2,
        );
        expect(tester.takeException(), isNull);
        expect(find.text('Read photos with AI'), ai ? findsOne : findsNothing);
        expect(find.text('Check this first'), ai ? findsOne : findsNothing);
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      }
    });
  }
}
