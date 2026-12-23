import 'package:flutter_test/flutter_test.dart';
import 'package:rebound_v2/models.dart';

Json entry(String raw, [String? id]) => {
  'raw': raw,
  'ingredientId': id,
  'name': raw,
};

AssessmentResult result({
  List<Json> ingredients = const [],
  List<String> unresolved = const [],
  List<Json> findings = const [],
  List<String>? avoided = const ['Fragrance'],
  Json? explanation,
  String status = 'insufficient_information',
}) => AssessmentResult({
  'id': 'one',
  'status': status,
  'formula': {
    'name': 'Cream',
    'ingredients': ingredients,
    'unresolved': unresolved,
  },
  'profile': {'avoidIngredients': avoided},
  'findings': findings,
  'explanation': explanation,
});

Json finding(String kind, String detail, [String? id]) => {
  'kind': kind,
  'detail': detail,
  'ingredientId': id,
};

void main() {
  final water = entry('Water', 'water');

  test('nothing is called clear while a name or preference is unchecked', () {
    expect(result(ingredients: [water]).verdict, Verdict.clear);
    final unknownName = result(
      ingredients: [water, entry('Moonlight')],
      unresolved: ['Moonlight'],
    );
    expect(unknownName.verdict, Verdict.partial);
    expect(unknownName.reasons.single, contains('1 of 2 names'));
    final unknownPreference = result(
      ingredients: [water],
      findings: [finding('unresolved_preference', '“Zyx” isn\'t a name…')],
    );
    expect(unknownPreference.verdict, Verdict.partial);
    expect(unknownPreference.reasons, contains('“Zyx” isn\'t a name…'));
    expect(result(ingredients: [water], avoided: []).verdict, Verdict.noList);
  });

  test('a certain match outranks a possible one, and both are explained', () {
    final both = result(
      ingredients: [entry('Parfum', 'fragrance'), entry('Musk', 'musk')],
      findings: [
        finding('possible_avoidance', 'Check “Musk”.', 'x'),
        finding(
          'avoidance_conflict',
          '“Parfum” is on this label.',
          'fragrance',
        ),
      ],
    );
    expect(both.verdict, Verdict.avoid);
    expect(both.headline, 'Has an ingredient you avoid');
    expect(both.reasons.take(2), [
      '“Parfum” is on this label.',
      'Check “Musk”.',
    ]);
    expect(both.ingredients.where(both.isAvoided).single['raw'], 'Parfum');
  });

  test('every member of an avoided group is counted and marked', () {
    final parabens = result(
      ingredients: [
        water,
        entry('Methylparaben', 'methylparaben'),
        entry('Ethylparaben', 'ethylparaben'),
      ],
      avoided: ['Parabens'],
      findings: [
        finding(
          'avoidance_conflict',
          '“Methylparaben”, “Ethylparaben” are on this label. They are parabens, and you asked to avoid those.',
        ),
      ],
    );
    expect(parabens.headline, 'Has 2 ingredients you avoid');
    expect(parabens.isAvoided(water), isFalse);
  });

  test('a corrected spelling that reveals an avoided ingredient is raised', () {
    const warning = '“Parfm” may be a misspelling of “Parfum”…';
    final suspected = result(
      ingredients: [entry('Parfm')],
      unresolved: ['Parfm'],
      explanation: {
        'conflicts': [warning],
      },
    );
    expect(suspected.verdict, Verdict.check);
    expect(suspected.reasons, contains(warning));
    // Snapshots saved by earlier versions repeat their findings here.
    final older = result(
      ingredients: [entry('Parfum', 'fragrance')],
      findings: [finding('avoidance_conflict', 'Listed.', 'fragrance')],
      explanation: {
        'conflicts': ['Parfum matches an ingredient you avoid.'],
      },
    );
    expect(older.reasons.first, 'Listed.');
    expect(older.reasons, hasLength(2));
  });

  test('sunscreens and medicines are never judged by their ingredients', () {
    final sunscreen = result(ingredients: [water], status: 'outside_scope');
    expect(sunscreen.reasons.last, contains('can\'t judge sun protection'));
  });

  test('dates are readable, and unreadable ones are left out', () {
    expect(formatDate('2026-09-22'), '22 Sep 2026');
    expect(formatDate('soon'), isNull);
    expect(formatDate(null), isNull);
  });

  test('avoided names are listed once and stay within the limits', () {
    const profile = SkinProfile(avoidIngredients: ['Fragrance']);
    expect(profile.avoiding(['fragrance', 'Retinol'])?.avoidIngredients, [
      'Fragrance',
      'Retinol',
    ]);
    expect(profile.avoiding(['A' * 101]), isNull);
    expect(
      profile.avoiding([for (var i = 0; i < 39; i++) 'Name $i']),
      isNotNull,
    );
    expect(profile.avoiding([for (var i = 0; i < 40; i++) 'Name $i']), isNull);
  });
}
