import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:rebound_v2/api.dart';
import 'package:rebound_v2/app_state.dart';
import 'package:rebound_v2/local_store.dart';
import 'package:rebound_v2/main.dart';
import 'package:rebound_v2/models.dart';
import 'package:rebound_v2/screens/home.dart';
import 'package:rebound_v2/screens/lookup.dart';
import 'package:rebound_v2/screens/result.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('live lookup, label confirmation, assessment and offline save', (
    tester,
  ) async {
    final store = await LocalStore.open(databasePath: 'integration-rebound.db');
    await store.clear();
    final state = AppState(store);
    await state.load();
    await state.updateProfile(
      const SkinProfile(
        skinType: 'dry',
        goals: ['hydration', 'sensitivity'],
        avoidIngredients: ['Phenoxyethanol'],
      ),
    );
    final api = ReboundApi();
    await tester.pumpWidget(ReboundApp(state: state, api: api));
    await tester.pumpAndSettle();
    expect(find.text('Scan a barcode'), findsOneWidget);
    // Bypass the physical camera; exercise the same route used after detection.
    final context = tester.element(find.byType(HomeScreen));
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const LookupScreen(barcode: '8809416470009'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.text('Advanced Snail 96 Mucin Power Essence · 100 mL'),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const Key('confirm-label')),
      350,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirm-label')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('See assessment'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('See assessment'));
    await tester.pumpAndSettle();
    expect(find.byType(ResultScreen), findsOneWidget);
    expect(find.text('An ingredient you avoid is listed'), findsOneWidget);
    expect(find.text('Not established'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Save assessment'),
      400,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save assessment'));
    await tester.pumpAndSettle();
    expect(state.saved, hasLength(1));
    expect(state.saved.single.hasConflict, isTrue);
    expect(state.saved.single.score, isNull);
    final savedId = state.saved.single.id;
    await tester.pumpWidget(const SizedBox.shrink());
    api.close();
    state.dispose();
    await store.close();
    // Reopen the actual platform database without any API connection.
    final reopened = await LocalStore.open(
      databasePath: 'integration-rebound.db',
    );
    expect((await reopened.saved()).single.id, savedId);
    expect((await reopened.profile()).skinType, 'dry');
    await reopened.clear();
    await reopened.close();
  });
}
