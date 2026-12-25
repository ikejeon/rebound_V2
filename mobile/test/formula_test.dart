import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:rebound_v2/api.dart';
import 'package:rebound_v2/app_state.dart';
import 'package:rebound_v2/label_text.dart';
import 'package:rebound_v2/local_store.dart';
import 'package:rebound_v2/models.dart';
import 'package:rebound_v2/screens/formula.dart';
import 'package:rebound_v2/screens/home.dart';
import 'package:rebound_v2/screens/result.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const candidate = <String, dynamic>{
  'id': 'formula-one',
  'name': 'Test serum',
  'ingredientsText': 'Aqua, Glycerol X',
  'category': 'serum',
  'useType': 'leave_on',
};

const assessment = <String, Object>{
  'id': 'assessment-one',
  'status': 'insufficient_information',
  'formula': {
    'name': 'Test serum',
    'rawText': 'Aqua, Glycerin',
    'ingredients': [],
    'unresolved': [],
  },
};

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
  });
  tearDown(() async {
    state.dispose();
    await store.close();
  });

  Future<void> open(
    WidgetTester tester,
    Object Function(String path, Json body) respond, {
    Widget screen = const FormulaScreen(candidate: candidate),
    // Tall enough to show the whole form, so that every control can be tapped.
    Size size = const Size(800, 2400),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = ReboundApi(
      baseUrl: 'https://example.test/api/v1',
      client: MockClient((request) async {
        final path = request.url.path.replaceFirst('/api/v1', '');
        final body = request.body.isEmpty
            ? <String, dynamic>{}
            : Json.from(jsonDecode(request.body) as Map);
        return http.Response.bytes(
          utf8.encode(jsonEncode(respond(path, body))),
          200,
        );
      }),
    );
    addTearDown(api.close);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: state),
          Provider.value(value: api),
        ],
        child: MaterialApp(home: screen),
      ),
    );
  }

  /// What the API says about a label with these [entries].
  Map<String, Object> names(
    List<String> entries, {
    Map<String, String?> unknown = const {},
  }) => {
    'ingredients': [
      for (final entry in entries)
        {
          'raw': entry,
          'ingredientId': unknown.containsKey(entry) ? null : entry,
        },
    ],
    'unresolved': [...unknown.keys],
    'suggestions': [
      for (final MapEntry(key: raw, value: name) in unknown.entries)
        if (name != null)
          {
            'tokenIndex': entries.indexOf(raw),
            'raw': raw,
            'proposedName': name,
          },
    ],
  };

  FilledButton assessButton(WidgetTester tester) =>
      tester.widget(find.widgetWithText(FilledButton, 'See my result'));

  testWidgets('only an unchanged, confirmed label can be assessed', (
    tester,
  ) async {
    Json? submitted;
    await open(tester, (path, body) {
      if (path == '/formulas/resolve') return names(['Aqua', 'Glycerin']);
      expect(path, '/assessments');
      submitted = Json.from(body['formula'] as Map);
      return assessment;
    });
    expect(assessButton(tester).onPressed, isNull);

    // Opting in to AI is not a label confirmation.
    await tester.tap(find.byType(Switch));
    await tester.pump();
    expect(assessButton(tester).onPressed, isNull);
    await tester.tap(find.byType(Switch));

    await tester.tap(find.byKey(const Key('confirm-label')));
    await tester.pump();
    expect(assessButton(tester).onPressed, isNotNull);
    await tester.enterText(
      find.byKey(const Key('ingredient-input')),
      'Aqua, Glycerin',
    );
    await tester.pump();
    expect(assessButton(tester).onPressed, isNull);
    expect(submitted, isNull);

    await tester.tap(find.byKey(const Key('confirm-label')));
    await tester.pump();
    await tester.tap(find.text('See my result'));
    await tester.pumpAndSettle();
    expect(find.byType(ResultScreen), findsOne);
    expect(submitted?['confirmed'], isTrue);
    expect(submitted?['ingredientsText'], 'Aqua, Glycerin');
  });

  testWidgets('a label is checked while it is edited, and fixed in one tap', (
    tester,
  ) async {
    final checked = <String>[];
    await open(tester, (path, body) {
      expect(path, '/formulas/resolve');
      final label = body['ingredientsText'] as String;
      checked.add(label);
      return label.startsWith('Glycerln')
          ? names(
              ['Glycerln', 'Aqua (Glycerln)', 'Moonlight', '1,2-Diol', 'Mlca'],
              unknown: {
                'Glycerln': 'Glycerin',
                'Moonlight': null,
                'Mlca': 'Mica',
              },
            )
          : names(
              ['Glycerin', 'Aqua (Glycerln)', 'Moonlight', '1,2-Diol', 'Mica'],
              unknown: {'Moonlight': null},
            );
    });
    const label = 'Glycerln, Aqua (Glycerln), Moonlight, 1, 2-Diol, Mlca';
    await tester.enterText(find.byKey(const Key('ingredient-input')), 'Gly');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(find.byKey(const Key('ingredient-input')), label);
    expect(checked, isEmpty, reason: 'the user is still typing');
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pumpAndSettle();
    expect(checked, [label]);
    expect(find.text('We recognize 2 of 5 names.'), findsOne);
    expect(find.textContaining('We don\'t know Moonlight.'), findsOne);
    expect(find.text('Your list says “Glycerln”.'), findsOne);

    await tester.tap(find.byKey(const Key('confirm-label')));
    await tester.tap(find.text('Use both'));
    await tester.pumpAndSettle();
    const corrected = 'Glycerin, Aqua (Glycerln), Moonlight, 1, 2-Diol, Mica';
    expect(checked, [label, corrected]);
    expect(find.text(corrected), findsOne);
    expect(find.text('We recognize 4 of 5 names.'), findsOne);
    expect(find.text('Use'), findsNothing);
    expect(assessButton(tester).onPressed, isNull, reason: 'the list changed');
  });

  testWidgets('a correction is used where the label spells the name apart', (
    tester,
  ) async {
    // The API tidies "l, 2-" and joins a name that is printed on two lines.
    await open(tester, (path, body) {
      final fixed = (body['ingredientsText'] as String).contains('diol');
      return fixed
          ? names(['Sodium PCA', '1,2-Hexanediol', 'Mica'])
          : names(
              ['Sodium PCA', '1,2-Hexanedoil', 'Mica'],
              unknown: {'1,2-Hexanedoil': '1,2-Hexanediol'},
            );
    });
    for (final apart in ['1, 2-Hexanedoil', 'l, 2-Hexanedoil']) {
      final box = find.byKey(const Key('ingredient-input'));
      await tester.enterText(box, 'Sodium\nPCA, $apart, Mica');
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pumpAndSettle();
      final text = tester
          .widget<TextField>(box)
          .controller!
          .buildTextSpan(context: tester.element(box), withComposing: false);
      expect(
        text.children?.whereType<TextSpan>().map((span) => span.text),
        contains(apart),
        reason: 'it is underlined',
      );
      await tester.tap(find.text('Use'));
      await tester.pumpAndSettle();
      expect(find.text('Sodium\nPCA, 1,2-Hexanediol, Mica'), findsOne);
      expect(find.text('Use'), findsNothing);
    }
  });

  testWidgets('AI looks up unknown names only when it is allowed', (
    tester,
  ) async {
    final launched = <String>[];
    const launcher = MethodChannel('plugins.flutter.io/url_launcher');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(launcher, (call) async {
      launched.add((call.arguments as Map)['url'] as String);
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(launcher, null));
    await open(tester, (path, body) {
      if (path == '/formulas/resolve') {
        return names(['Aqua', 'Glycerol X'], unknown: {'Glycerol X': null});
      }
      expect(path, '/formulas/identify');
      return {
        'suggestions': [
          {
            'tokenIndex': 1,
            'raw': 'Glycerol X',
            'proposedName': 'Glycerin',
            'sourceIds': ['glycerin'],
          },
        ],
        'sources': [
          {'id': 'aqua', 'title': 'Aqua', 'url': 'https://fda.gov/aqua'},
          {'id': 'glycerin', 'title': 'Glycerin', 'url': 'https://fda.gov/gly'},
        ],
      };
    });
    await tester.enterText(
      find.byKey(const Key('ingredient-input')),
      'Aqua,Glycerol X',
    );
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pumpAndSettle();
    expect(find.textContaining('We don\'t know Glycerol X.'), findsOne);
    expect(find.text('Look it up with AI'), findsNothing);

    await tester.tap(find.byType(Switch));
    await tester.pump();
    await tester.tap(find.text('Look it up with AI'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('1 source'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open the page'));
    await tester.pumpAndSettle();
    expect(launched, ['https://fda.gov/gly']);
    Navigator.pop(tester.element(find.text('Open the page')));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Use'));
    await tester.pumpAndSettle();
    expect(find.text('Aqua,Glycerin'), findsOne);
  });

  void answer(
    WidgetTester tester,
    String channel,
    Object? Function(MethodCall call) reply,
  ) {
    final messenger = tester.binding.defaultBinaryMessenger;
    final target = MethodChannel(channel);
    messenger.setMockMethodCallHandler(target, (call) async => reply(call));
    addTearDown(() => messenger.setMockMethodCallHandler(target, null));
  }

  /// Has the text reader find these [blocks] in any photo, one below the other.
  void showText(WidgetTester tester, List<String> blocks) => answer(
    tester,
    'google_mlkit_text_recognizer',
    (call) => call.method == 'vision#startTextRecognizer'
        ? {
            'text': blocks.join('\n'),
            'blocks': [
              for (final (index, block) in blocks.indexed)
                {
                  'text': block,
                  'rect': {'left': 0, 'top': 0, 'right': 1, 'bottom': 1},
                  'recognizedLanguages': <String>[],
                  'points': <Object>[],
                  'lines': [
                    for (final (row, line) in block.split('\n').indexed)
                      {
                        'text': line,
                        'rect': {
                          'left': 0,
                          'top': index * 100 + row * 12,
                          'right': line.length * 6,
                          'bottom': index * 100 + row * 12 + 10,
                        },
                        'recognizedLanguages': <String>[],
                        'points': <Object>[],
                        'elements': <Object>[],
                      },
                  ],
                },
            ],
          }
        : null,
  );

  testWidgets('a photographed label is joined, then needs confirmation', (
    tester,
  ) async {
    // As Android leaves a library photo: resized, and full size in a folder.
    final cache = Directory.systemTemp.createTempSync('rebound-photo');
    addTearDown(() => cache.deleteSync(recursive: true));
    final original = File('${cache.path}/picked/label.jpg')
      ..createSync(recursive: true);
    final other = File('${cache.path}/picked/other.jpg')..createSync();
    final copy = File('${cache.path}/scaled_label.jpg')..createSync();
    answer(tester, 'plugins.flutter.io/image_picker', (_) => copy.path);
    showText(tester, ['Aqua, Sodium\nHyaluronate', 'Directions: apply daily']);
    await open(tester, (path, body) {
      expect(path, '/formulas/resolve');
      return names(['Aqua', 'Sodium Hyaluronate']);
    });
    await tester.tap(find.byKey(const Key('confirm-label')));
    await tester.pump();
    expect(assessButton(tester).onPressed, isNotNull);

    await tester.tap(find.text('Take photo'));
    await tester.pumpAndSettle();
    expect(
      find.text('Aqua, Sodium Hyaluronate\nDirections: apply daily'),
      findsOne,
    );
    expect(copy.existsSync(), isFalse, reason: 'the photo is not kept');
    expect(original.existsSync(), isFalse, reason: 'nor is its original copy');
    expect(other.existsSync(), isTrue, reason: 'other files are left alone');
    expect(assessButton(tester).onPressed, isNull);
  });

  /// Knows the names in [known], and puts [label] in the box from a photo.
  Future<void> photograph(
    WidgetTester tester,
    List<String> label,
    Set<String> known, {
    Size size = const Size(800, 2400),
  }) async {
    final photo = File('${Directory.systemTemp.path}/rebound-test-label.jpg');
    answer(tester, 'plugins.flutter.io/image_picker', (_) {
      photo.createSync();
      return photo.path;
    });
    showText(tester, label);
    await open(tester, screen: const FormulaScreen(), size: size, (path, body) {
      final listed = splitNames(body['ingredientsText'] as String);
      return names(
        listed,
        unknown: {
          for (final name in listed)
            if (!known.contains(name)) name: null,
        },
      );
    });
    await tester.tap(find.text('Take photo'));
    await tester.pumpAndSettle();
  }

  for (final (size, scale) in const [
    (Size(375, 667), 1.0),
    (Size(375, 667), 2.0),
    (Size(390, 844), 2.0),
  ]) {
    testWidgets('a failed photo says so in view on $size at ${scale}x text', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      final photo = File('${Directory.systemTemp.path}/rebound-empty.jpg');
      var allowed = false;
      answer(tester, 'plugins.flutter.io/image_picker', (_) {
        if (!allowed) throw PlatformException(code: 'camera_access_denied');
        photo.createSync();
        return photo.path;
      });
      showText(tester, []);
      final opened = <String>[];
      answer(tester, 'rebound/settings', (call) {
        opened.add(call.method);
        return null;
      });
      await open(
        tester,
        (_, _) => names(['Aqua']),
        screen: const FormulaScreen(),
        size: size,
      );
      Future<void> press(String button) async {
        await tester.ensureVisible(find.text(button));
        await tester.pumpAndSettle();
        await tester.tap(find.text(button));
        await tester.pumpAndSettle();
      }

      await press('Take photo');
      expect(
        find.textContaining('isn\'t allowed to use your camera').hitTestable(),
        findsOne,
      );
      await press('Open Settings');
      expect(opened, ['open']);

      allowed = true;
      await press('Take photo');
      expect(
        find.textContaining('couldn\'t find any text').hitTestable(),
        findsOne,
      );
      expect(find.text('Open Settings'), findsNothing);
    });
  }

  testWidgets('a photo of the rest that fails says so in view', (tester) async {
    await photograph(
      tester,
      ['Ingredients: Aqua, Mica, Talc'],
      {'Aqua', 'Mica', 'Talc'},
      size: const Size(375, 667),
    );
    showText(tester, []);
    await tester.ensureVisible(find.text('Add a photo of the rest'));
    await tester.pumpAndSettle();
    expect(find.text('Take photo').hitTestable(), findsNothing);
    await tester.tap(find.text('Add a photo of the rest'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('couldn\'t find any text').hitTestable(),
      findsOne,
    );
  });

  testWidgets('a look-up with AI always ends with an answer', (tester) async {
    Object found = {'status': 'unavailable', 'suggestions': []};
    await open(tester, (path, body) {
      if (path == '/formulas/identify') return found;
      return names(
        ['Aqua', 'Glycerol X', 'Moonlight'],
        unknown: {'Glycerol X': null, 'Moonlight': null},
      );
    });
    await tester.enterText(
      find.byKey(const Key('ingredient-input')),
      'Aqua, Glycerol X, Moonlight',
    );
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Switch));
    await tester.pump();
    final lookUp = find.text('Look them up with AI');
    await tester.tap(lookUp);
    await tester.pumpAndSettle();
    expect(find.textContaining('couldn\'t look that up'), findsOne);
    expect(lookUp, findsOne, reason: 'to try it again');

    found = {
      'status': 'available',
      'suggestions': [
        {'tokenIndex': 1, 'raw': 'Glycerol X', 'proposedName': 'Glycerin'},
      ],
    };
    await tester.tap(lookUp);
    await tester.pumpAndSettle();
    expect(find.textContaining('couldn\'t look that up'), findsNothing);
    expect(find.text('Glycerin'), findsOne);
    expect(find.textContaining('AI found no match for Moonlight.'), findsOne);
    expect(lookUp, findsNothing);
  });

  testWidgets('only the list is taken, and names apart from it are offered', (
    tester,
  ) async {
    await photograph(
      tester,
      [
        'GLOW, soft skin',
        'Ingredients: Aqua, Mica, Talc',
        'Fragrance, Mica',
        'Directions: apply daily',
      ],
      {'Aqua', 'Mica', 'Talc', 'Fragrance'},
    );
    expect(find.text('Aqua, Mica, Talc'), findsOne);
    expect(find.textContaining('Fragrance is printed apart'), findsOne);

    await tester.tap(find.text('Add it'));
    await tester.pumpAndSettle();
    expect(find.text('Aqua, Mica, Talc, Fragrance'), findsOne);
    expect(find.text('Also in your photo'), findsNothing);

    await tester.tap(find.text('Show all the text'));
    await tester.pumpAndSettle();
    expect(find.textContaining('GLOW, soft skin\nIngredients'), findsOne);
    expect(find.text('Show all the text'), findsNothing);
  });

  testWidgets('a second photo adds the rest of a long list', (tester) async {
    await photograph(
      tester,
      ['Ingredients: Aqua, Mica, Talc,'],
      {'Aqua', 'Mica', 'Talc', 'Silica', 'Kaolin', 'Retinol'},
    );
    showText(tester, ['Mica, Talc, Silica, Kaolin, Retinol']);
    await tester.tap(find.text('Add a photo of the rest'));
    await tester.pumpAndSettle();
    expect(find.text('Aqua, Mica, Talc, Silica, Kaolin, Retinol'), findsOne);
  });

  testWidgets('a photo that is hard to read asks for a better one', (
    tester,
  ) async {
    await photograph(tester, ['Ingredients: Aqua, Mxa, Tlac, Slca'], {'Aqua'});
    expect(find.textContaining('hard to read'), findsOne);
    await tester.enterText(
      find.byKey(const Key('ingredient-input')),
      'Aqua, Aqua',
    );
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pumpAndSettle();
    expect(find.textContaining('hard to read'), findsNothing);
  });

  const product = {...candidate, 'brand': 'Example'};
  const box = Key('ingredient-input');
  String label(WidgetTester tester) =>
      tester.widget<TextField>(find.byKey(box)).controller!.text;

  testWidgets('a list is kept until it is checked', (tester) async {
    await open(tester, screen: const HomeScreen(), (path, _) {
      if (path == '/products') return [product];
      return path == '/assessments' ? assessment : names(['Aqua', 'Mica']);
    });
    Future<void> check(String product) async {
      await tester.pumpAndSettle();
      await tester.tap(find.text(product));
      await tester.pumpAndSettle();
    }

    Future<void> leave() async {
      await tester.pageBack();
      await tester.pumpAndSettle();
    }

    const mine = 'Check an ingredient list';
    await check(mine);
    expect(find.text('Start over'), findsNothing);
    await tester.enterText(find.byKey(box), 'Aqua, Mica');
    await leave();

    // Each product has its own list.
    await check('Test serum');
    expect(label(tester), 'Aqua, Glycerol X');
    expect(find.text('Start over'), findsNothing);
    await tester.enterText(find.byKey(box), 'Aqua, Glycerin');
    await leave();
    await check('Test serum');
    expect(label(tester), 'Aqua, Glycerin');
    await tester.tap(find.text('Start over'));
    await tester.pumpAndSettle();
    expect(label(tester), 'Aqua, Glycerol X');
    await leave();

    await check(mine);
    expect(label(tester), 'Aqua, Mica');
    expect(find.text('This is the list you were working on.'), findsOne);
    expect(find.text('We recognize every name.'), findsOne);
    expect(assessButton(tester).onPressed, isNull);
    await tester.tap(find.byKey(const Key('confirm-label')));
    await tester.pump();
    await tester.tap(find.text('See my result'));
    await tester.pumpAndSettle();
    await leave();
    expect(label(tester), 'Aqua, Mica');
    await leave();
    await check(mine);
    expect(label(tester), isEmpty);
  });

  testWidgets('a list that was replaced can be brought back', (tester) async {
    await photograph(
      tester,
      ['GLOW, soft skin', 'Ingredients: Aqua, Mxca, Talc'],
      {'Aqua', 'Mica', 'Talc'},
    );
    final bringBack = find.text('Bring it back');
    expect(bringBack, findsNothing);
    Future<void> press(String button) async {
      await tester.tap(find.text(button));
      await tester.pumpAndSettle();
    }

    await tester.enterText(find.byKey(box), 'Aqua, Mica, Talc');
    await press('Show all the text');
    expect(label(tester), startsWith('GLOW'));
    await press('Bring it back');
    expect(label(tester), 'Aqua, Mica, Talc');
    expect(find.text('Show all the text'), findsOne);
    // Bringing it back replaced the other, which is not lost either.
    await press('Bring it back');
    expect(label(tester), startsWith('GLOW'));
    await press('Bring it back');

    showText(tester, ['Ingredients: Silica, Kaolin, Retinol']);
    await press('Take photo');
    expect(label(tester), 'Silica, Kaolin, Retinol');
    await press('Bring it back');
    expect(label(tester), 'Aqua, Mica, Talc');
  });

  testWidgets('the way back to a replaced list is in view', (tester) async {
    await photograph(
      tester,
      ['GLOW, soft skin', 'Ingredients: Aqua, Mica, Talc'],
      {'Aqua', 'Mica', 'Talc'},
      size: const Size(375, 667),
    );
    await tester.ensureVisible(find.text('Show all the text'));
    await tester.pumpAndSettle();
    expect(find.text('My photos').hitTestable(), findsNothing);
    await tester.tap(find.text('Show all the text'));
    await tester.pumpAndSettle();
    expect(find.text('Bring it back').hitTestable(), findsOne);
  });

  testWidgets(
    'a photo of the rest joins its list after Android closed the app',
    (tester) async {
      Future<void> start(Object? Function(MethodCall) camera) async {
        answer(tester, 'plugins.flutter.io/image_picker', camera);
        await open(tester, screen: const HomeScreen(), (path, body) {
          if (path == '/products') return [product];
          return names(splitNames(body['ingredientsText'] as String));
        });
        await tester.pumpAndSettle();
      }

      final photo = File('${Directory.systemTemp.path}/rebound-rest-photo.jpg')
        ..createSync();
      showText(tester, ['Ingredients: Aqua, Mxca, Talc,']);
      var closed = false;
      await start(
        (call) => call.method == 'retrieve'
            ? null
            : closed
            ? Completer<Object?>().future
            : photo.path,
      );
      await tester.tap(find.text('Test serum'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Take photo'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(box), 'Aqua, Mica, Talc');
      await tester.pumpAndSettle();
      closed = true;
      await tester.tap(find.text('Add a photo of the rest'));
      await tester.pump();

      // The app is gone. It starts again with only what the phone has kept.
      final stored = AppState(store);
      addTearDown(stored.dispose);
      await tester.runAsync(stored.load);
      await tester.pumpWidget(const SizedBox());
      final running = state;
      state = stored;
      addTearDown(() => state = running);
      photo.createSync();
      showText(tester, ['Talc, Silica, Kaolin, Retinol, Panthenol']);
      await start((call) {
        expect(call.method, 'retrieve');
        return {
          'type': 'image',
          'path': photo.path,
          'pathList': [photo.path],
        };
      });
      expect(
        label(tester),
        'Aqua, Mica, Talc, Silica, Kaolin, Retinol, Panthenol',
      );
      expect(find.text('Test serum'), findsOne);
      expect(find.text('This is the list you were working on.'), findsOne);
    },
  );

  testWidgets('a photo survives Android closing the app behind the camera', (
    tester,
  ) async {
    final photo = File('${Directory.systemTemp.path}/rebound-lost-photo.jpg')
      ..createSync();
    answer(tester, 'plugins.flutter.io/image_picker', (call) {
      expect(call.method, 'retrieve');
      return {
        'type': 'image',
        'path': photo.path,
        'pathList': [photo.path],
      };
    });
    showText(tester, ['Aqua, Mica']);
    await open(
      tester,
      (path, _) => path == '/products' ? <Object>[] : names(['Aqua', 'Mica']),
      screen: const HomeScreen(),
    );
    await tester.pumpAndSettle();
    expect(find.text('Aqua, Mica'), findsOne);
    expect(find.text('We recognize every name.'), findsOne);
    expect(photo.existsSync(), isFalse);
  });
}
