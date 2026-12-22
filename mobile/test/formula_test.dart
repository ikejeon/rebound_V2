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
      tester.widget(find.widgetWithText(FilledButton, 'See assessment'));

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
    await tester.tap(find.text('Add an AI explanation'));
    await tester.pump();
    expect(assessButton(tester).onPressed, isNull);
    await tester.tap(find.text('Add an AI explanation'));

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
    await tester.tap(find.text('See assessment'));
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
    await tester.tap(find.text('Add an AI explanation'));
    await tester.pump();
    await tester.tap(find.text('Check ingredient names'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Names needing review: Glycerol X'), findsOne);

    await tester.tap(find.text('Review suggested source'));
    await tester.pumpAndSettle();
    expect(launched, ['https://fda.gov/gly']);

    await tester.tap(find.text('Could “Glycerol X” mean “Glycerin”?'));
    await tester.pumpAndSettle();
    expect(find.text('Aqua, Glycerin'), findsOne);
    expect(find.textContaining('Names needing review'), findsNothing);
    expect(assessButton(tester).onPressed, isNull);
  });
}
