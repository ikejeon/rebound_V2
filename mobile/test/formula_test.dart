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
import 'package:rebound_v2/local_store.dart';
import 'package:rebound_v2/models.dart';
import 'package:rebound_v2/screens/formula.dart';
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
    Map<String, Object> Function(String path, Json body) respond,
  ) async {
    // Tall enough to build the whole form, so finders see every control.
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = ReboundApi(
      baseUrl: 'https://example.test/api/v1',
      client: MockClient((request) async {
        final path = request.url.path.replaceFirst('/api/v1', '');
        final body = Json.from(jsonDecode(request.body) as Map);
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
        child: const MaterialApp(home: FormulaScreen(candidate: candidate)),
      ),
    );
  }

  FilledButton assessButton(WidgetTester tester) =>
      tester.widget(find.widgetWithText(FilledButton, 'See my result'));

  testWidgets('only an unchanged, confirmed label can be assessed', (
    tester,
  ) async {
    Json? submitted;
    await open(tester, (path, body) {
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

  testWidgets('a suggestion opens its own source and edits only its token', (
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
        return {
          'ingredients': [
            {'raw': 'Aqua'},
            {'raw': 'Glycerol X'},
          ],
          'unresolved': ['Glycerol X'],
        };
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
    await tester.tap(find.byType(Switch));
    await tester.pump();
    await tester.tap(find.text('Check the spelling'));
    await tester.pumpAndSettle();
    expect(find.textContaining('We don\'t recognize Glycerol X'), findsOne);

    await tester.tap(find.text('1 source'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open the page'));
    await tester.pumpAndSettle();
    expect(launched, ['https://fda.gov/gly']);
    Navigator.pop(tester.element(find.text('Open the page')));
    await tester.pumpAndSettle();

    expect(find.text('Did you mean “Glycerin”?'), findsOne);
    await tester.tap(find.text('Use this name'));
    await tester.pumpAndSettle();
    expect(find.text('Aqua, Glycerin'), findsOne);
    expect(find.textContaining('We don\'t recognize'), findsNothing);
    expect(assessButton(tester).onPressed, isNull);
  });

  testWidgets('a photographed label is joined, then needs confirmation', (
    tester,
  ) async {
    void answer(String channel, Object? Function(MethodCall call) reply) {
      final messenger = tester.binding.defaultBinaryMessenger;
      final target = MethodChannel(channel);
      messenger.setMockMethodCallHandler(target, (call) async => reply(call));
      addTearDown(() => messenger.setMockMethodCallHandler(target, null));
    }

    Json block(String text) => {
      'text': text,
      'rect': {'left': 0, 'top': 0, 'right': 1, 'bottom': 1},
      'recognizedLanguages': <String>[],
      'points': <Object>[],
      'lines': <Object>[],
    };
    const lines = ['Aqua, Sodium\nHyaluronate', 'Directions: apply daily'];
    // As Android leaves a library photo: resized, and full size in a folder.
    final cache = Directory.systemTemp.createTempSync('rebound-photo');
    addTearDown(() => cache.deleteSync(recursive: true));
    final original = File('${cache.path}/picked/label.jpg')
      ..createSync(recursive: true);
    final other = File('${cache.path}/picked/other.jpg')..createSync();
    final copy = File('${cache.path}/scaled_label.jpg')..createSync();
    answer('plugins.flutter.io/image_picker', (_) => copy.path);
    answer(
      'google_mlkit_text_recognizer',
      (call) => call.method == 'vision#startTextRecognizer'
          ? {'text': lines.join('\n'), 'blocks': lines.map(block).toList()}
          : null,
    );
    await open(tester, (path, body) => fail('Nothing is sent yet'));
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
}
