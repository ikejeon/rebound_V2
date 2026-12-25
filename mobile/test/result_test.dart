import 'package:flutter_test/flutter_test.dart';
import 'package:rebound_v2/models.dart';

Json entry(String raw, [String? id]) => {
  'raw': raw,
  'ingredientId': id,
  'name': raw,
};

/// A result for the list [avoided], read while the user avoids [today]. An
/// [older] version did not store the names as they were typed.
Reading result({
  List<Json> ingredients = const [],
  List<String> unresolved = const [],
  List<Json> findings = const [],
  List<String> avoided = const ['Fragrance'],
  List<String>? today,
  bool older = false,
  Json? explanation,
  String status = 'insufficient_information',
}) => Reading(
  AssessmentResult({
    'id': 'one',
    'status': status,
    'formula': {
      'name': 'Cream',
      'ingredients': ingredients,
      'unresolved': unresolved,
    },
    'profile': {
      'avoidIngredients': [for (final name in avoided) name.toLowerCase()],
    },
    if (!older) 'checkedFor': avoided,
    'findings': findings,
    'explanation': explanation,
  }),
  SkinProfile(avoidIngredients: today ?? avoided),
);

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
    expect(
      both.result.ingredients.where(both.isAvoided).single['raw'],
      'Parfum',
    );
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

  test('an all-clear holds only for the list it was made for', () {
    for (final older in [false, true]) {
      Verdict verdict(List<String> today) => result(
        ingredients: [water],
        avoided: ['Fragrance', 'Alcohol Denat.'],
        today: today,
        older: older,
      ).verdict;
      expect(verdict(['alcohol denat', 'FRAGRANCE']), Verdict.clear);
      expect(verdict(['Fragrance']), Verdict.changed);
      expect(verdict(['Fragrance', 'Retinol']), Verdict.changed);
      expect(
        verdict(['Fragrance', 'Alcohol Denat.', 'Retinol']),
        Verdict.changed,
      );
      expect(verdict([]), Verdict.noList);
    }
    expect(
      result(ingredients: [water], avoided: [], today: ['Retinol']).verdict,
      Verdict.changed,
    );
    expect(result(ingredients: [water], today: ['Retinol']).reasons, [
      contains('Your list has changed'),
    ]);
    // The API may have rewritten a name, so an old result cannot tell.
    expect(
      result(ingredients: [water], today: ['Parfum'], older: true).reasons,
      [contains('Your list may have changed')],
    );
  });

  test('names added to the list are compared with the label', () {
    final parfum = {...entry('Parfum', 'fragrance'), 'name': 'Fragrance'};
    Reading adding(String name) => result(
      ingredients: [
        water,
        parfum,
        entry('Methylparaben', 'methylparaben'),
        entry('Cetearyl Alcohol', 'cetearyl alcohol'),
      ],
      avoided: ['Retinol'],
      today: ['Retinol', name],
    );
    for (final name in ['parfum', 'Fragrance']) {
      expect(adding(name).verdict, Verdict.avoid);
      expect(adding(name).isAvoided(parfum), isTrue);
      expect(adding(name).isAvoided(water), isFalse);
      expect(adding(name).reasons.last, contains('may not cover everything'));
    }
    for (final name in ['Parabens', 'Alcohol']) {
      expect(adding(name).verdict, Verdict.check);
    }
    for (final name in ['Mica', 'Alcohol Denat.', 'Cohol', 'Silicones']) {
      expect(adding(name).verdict, Verdict.changed);
    }
  });

  test('a warning about a group stays while the avoided name is on the list', () {
    Reading today(List<String> names) => result(
      ingredients: [water, entry('SD Alcohol 40-B', 'sd alcohol 40-b')],
      avoided: ['Alcohol Denat.', 'Retinol'],
      findings: [
        finding(
          'avoidance_conflict',
          '“SD Alcohol 40-B” is on this label. It is a denatured alcohol, and you asked to avoid “Alcohol Denat.”.',
        ),
      ],
      today: names,
    );
    expect(today(['Alcohol Denat.']).verdict, Verdict.avoid);
    expect(today(['Alcohol Denat.', 'Mica']).verdict, Verdict.avoid);
    expect(today(['Retinol']).verdict, Verdict.changed);
  });

  test('a warning stays while its ingredient is on the list', () {
    Reading today(List<String> names, {bool older = false}) => result(
      ingredients: [water, entry('Methylparaben', 'methylparaben')],
      avoided: ['Parabens', 'Retinol'],
      findings: [
        finding(
          'avoidance_conflict',
          '“Methylparaben” is on this label. It is a paraben, and you asked to avoid those.',
        ),
      ],
      today: names,
      older: older,
    );
    for (final older in [false, true]) {
      expect(today(['Parabens'], older: older).verdict, Verdict.avoid);
      expect(
        today(['Parabens', 'Retinol', 'Mica'], older: older).verdict,
        Verdict.avoid,
      );
      expect(today(['Retinol'], older: older).verdict, Verdict.changed);
      expect(today([], older: older).verdict, Verdict.noList);
      expect(today([], older: older).reasons, [contains('every name')]);
    }
  });

  test('a warning about a group stays, however the group is typed', () {
    for (final name in ['Silicone', 'Silicones']) {
      for (final (listed, older) in [
        (['Dimethicone'], false),
        (['Dimethicone', 'Dimethiconol'], false),
        (['Dimethicone', 'Dimethiconol'], true),
      ]) {
        final names = listed.map((name) => '“$name”').join(', ');
        final group = listed.length == 1
            ? 'is on this label. It is a silicone'
            : 'are on this label. They are silicones';
        Verdict verdict(List<String> today) => result(
          ingredients: [for (final name in listed) entry(name, name)],
          avoided: [name, 'Ascorbic Acid'],
          findings: [
            finding(
              'avoidance_conflict',
              '$names $group, and you asked to avoid those.',
            ),
          ],
          today: today,
          older: older,
        ).verdict;
        expect(verdict([name, 'Vitamin C']), Verdict.avoid);
        expect(verdict(['Ascorbic Acid']), Verdict.changed);
      }
    }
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
