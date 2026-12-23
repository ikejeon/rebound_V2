typedef Json = Map<String, dynamic>;

const goalLabels = <String, String>{
  'hydration': 'Hydration',
  'dryness': 'Dryness',
  'barrier_support': 'Barrier support',
  'sensitivity': 'Sensitivity',
  'oiliness': 'Oiliness',
  'breakouts': 'Breakouts',
  'pigmentation': 'Uneven tone',
  'texture': 'Texture',
  'visible_aging': 'Visible aging',
};
const categoryLabels = <String, String>{
  'unknown': 'Not sure',
  'cleanser': 'Cleanser',
  'moisturizer': 'Moisturizer',
  'serum': 'Serum',
  'essence': 'Essence',
  'toner': 'Toner',
  'face_oil': 'Face oil',
  'mask': 'Mask',
  'sunscreen': 'Sunscreen',
  'drug': 'Acne treatment or medicine',
};

const useTypeLabels = <String, String>{
  'unknown': 'Not sure',
  'leave_on': 'It stays on the skin',
  'rinse_off': 'It is rinsed off',
};
const skinTypeLabels = <String, String>{
  'unknown': 'Not sure',
  'normal': 'Normal',
  'dry': 'Dry',
  'oily': 'Oily',
  'combination': 'Combination',
};

/// What the user must know before asking for an AI explanation.
const aiDisclosure =
    'AI writes what the ingredients are known for, with links to its sources. '
    'Ingredient names go to Tavily, a search service. The ingredients and your '
    'skin profile go to DeepSeek, an AI service based in China.';

/// A missing score is never shown as zero.
String formatScore(int? score) =>
    score == null ? 'No score yet' : '$score / 100';

/// "1 name", "2 names".
String count(int number, String noun) =>
    '$number $noun${number == 1 ? '' : 's'}';

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// An API date or timestamp as "22 Sep 2026" in local time; null if unreadable.
String? formatDate(Object? iso) {
  final date = iso is String ? DateTime.tryParse(iso)?.toLocal() : null;
  return date == null
      ? null
      : '${date.day} ${_months[date.month - 1]} ${date.year}';
}

class SkinProfile {
  /// The most avoided ingredients, and the longest name, the API accepts.
  static const maxAvoided = 40;
  static const maxNameLength = 100;

  final String skinType;
  final List<String> goals;
  final List<String> avoidIngredients;
  final List<Json> observations;
  const SkinProfile({
    this.skinType = 'unknown',
    this.goals = const [],
    this.avoidIngredients = const [],
    this.observations = const [],
  });
  factory SkinProfile.fromJson(Json json) => SkinProfile(
    skinType: json['skinType'] as String? ?? 'unknown',
    goals: List<String>.from(json['goals'] ?? []),
    avoidIngredients: List<String>.from(json['avoidIngredients'] ?? []),
    observations: List<Json>.from(json['observations'] ?? []),
  );
  SkinProfile copyWith({
    String? skinType,
    List<String>? goals,
    List<String>? avoidIngredients,
    List<Json>? observations,
  }) => SkinProfile(
    skinType: skinType ?? this.skinType,
    goals: goals ?? this.goals,
    avoidIngredients: avoidIngredients ?? this.avoidIngredients,
    observations: observations ?? this.observations,
  );

  /// Adds [names] that are not listed yet; null when that breaks a limit.
  SkinProfile? avoiding(Iterable<String> names) {
    final known = {for (final name in avoidIngredients) name.toLowerCase()};
    final all = [
      ...avoidIngredients,
      for (final name in names)
        if (known.add(name.toLowerCase())) name,
    ];
    return all.length > maxAvoided ||
            all.any((name) => name.length > maxNameLength)
        ? null
        : copyWith(avoidIngredients: all);
  }

  Json toJson() => {
    'skinType': skinType,
    'goals': goals,
    'avoidIngredients': avoidIngredients,
    'observations': observations,
  };
  Json toApi() => {
    'skinType': skinType,
    'avoidIngredients': avoidIngredients,
    'observations': observations,
  };
}

/// What a result means for someone checking a product against their list.
enum Verdict {
  /// The label lists an ingredient the user avoids.
  avoid,

  /// Something on the label resembles an avoided ingredient.
  check,

  /// Nothing was found, but some names could not be checked.
  partial,

  /// Every name was checked and none is avoided.
  clear,

  /// The user has not listed anything to avoid.
  noList,
}

class AssessmentResult {
  final Json data;
  const AssessmentResult(this.data);
  String get id =>
      data['snapshotId'] as String? ??
      ((data['explanation'] as Map?)?['explanationId'] as String?) ??
      data['id'] as String;
  String get coreId => data['id'] as String;
  Json? get explanation =>
      data['explanation'] is Map ? Json.from(data['explanation'] as Map) : null;
  Json get formula => Json.from(data['formula'] as Map);
  String get name => formula['name'] as String;
  String get brand => formula['brand'] as String? ?? '';
  String get status => data['status'] as String;
  int? get score => data['overallScore'] as int?;
  List<Json> get findings => List<Json>.from(data['findings'] ?? []);
  List<Json> get goals => List<Json>.from(data['goals'] ?? []);
  List<Json> get ingredients => List<Json>.from(formula['ingredients'] ?? []);
  List<String> get unresolved => List<String>.from(formula['unresolved'] ?? []);

  List<String> _details(String kind) => [
    for (final finding in findings)
      if (finding['kind'] == kind) finding['detail'] as String,
  ];
  bool get hasConflict => _details('avoidance_conflict').isNotEmpty;

  /// Corrections that may reveal an avoided ingredient. Older snapshots also
  /// repeat conflicts here, which their findings already describe.
  List<String> get _suspected => [
    for (final text in explanation?['conflicts'] as List? ?? [])
      if (!(text as String).endsWith('matches an ingredient you avoid.')) text,
  ];

  Verdict get verdict {
    if (hasConflict) return Verdict.avoid;
    if (_details('possible_avoidance').isNotEmpty || _suspected.isNotEmpty) {
      return Verdict.check;
    }
    final avoided = (data['profile'] as Map?)?['avoidIngredients'] as List?;
    if (avoided == null || avoided.isEmpty) return Verdict.noList;
    return unresolved.isEmpty && _details('unresolved_preference').isEmpty
        ? Verdict.clear
        : Verdict.partial;
  }

  String get headline => switch (verdict) {
    Verdict.avoid => switch (ingredients.where(isAvoided).length) {
      > 1 && final number => 'Has $number ingredients you avoid',
      _ => 'Has an ingredient you avoid',
    },
    Verdict.check => 'May have something you avoid',
    Verdict.partial => 'Nothing you avoid was found',
    Verdict.clear => 'Nothing you avoid is listed',
    Verdict.noList => count(ingredients.length, 'ingredient'),
  };

  /// The reasons for the headline, and what could not be checked.
  List<String> get reasons => [
    ..._details('avoidance_conflict'),
    ..._details('possible_avoidance'),
    ..._suspected,
    ..._details('unresolved_preference'),
    if (unresolved.isEmpty)
      'We recognized every name on this label.'
    else
      'We didn\'t recognize ${unresolved.length} of '
          '${count(ingredients.length, 'name')} on this label, so check '
          '${unresolved.length == 1 ? 'it' : 'those'} yourself.',
    if (status == 'outside_scope')
      'Rebound can\'t judge sun protection or medicines. Follow the '
          'directions on the product.',
  ];

  /// Whether [ingredient] is one the findings say the user avoids.
  bool isAvoided(Json ingredient) => findings.any(
    (finding) =>
        finding['kind'] == 'avoidance_conflict' &&
        // A finding without an ingredient quotes the entries it is about.
        (finding['ingredientId'] == null
            ? (finding['detail'] as String)
                  .split(' on this label.')
                  .first
                  .contains('“${ingredient['raw']}”')
            : finding['ingredientId'] == ingredient['ingredientId']),
  );

  String get scoreLabel => formatScore(score);

  /// Source details fetched so far, kept with a saved snapshot for offline use.
  Json get evidenceDetails =>
      Json.from(data['evidenceDetails'] as Map? ?? const {});
}
