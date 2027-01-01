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

/// What the user agrees to before a photo is sent.
const photoDisclosure =
    'Photos of labels go through Rebound, which doesn\'t keep them, to '
    'Anthropic, an AI company in the US. It normally deletes them within 30 '
    'days. Where and when a photo was taken is removed first.\n\n'
    'Everything else in the picture is sent, so photograph only the label. You '
    'can turn this off at any time.';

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

  /// The user's list has changed, and not all of it was checked.
  changed,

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
      (isExplained ? explanation!['explanationId'] as String? : null) ??
      data['id'] as String;
  String get coreId => data['id'] as String;
  Json? get explanation =>
      data['explanation'] is Map ? Json.from(data['explanation'] as Map) : null;

  /// Whether [explanation] is about this check, and not kept from one before.
  bool get isExplained =>
      explanation != null && explanation!['fromEarlierCheck'] != true;
  Json get formula => Json.from(data['formula'] as Map);
  String get name => formula['name'] as String;
  String get brand => formula['brand'] as String? ?? '';
  String get status => data['status'] as String;
  int? get score => data['overallScore'] as int?;
  List<Json> get findings => List<Json>.from(data['findings'] ?? []);
  List<Json> get goals => List<Json>.from(data['goals'] ?? []);
  List<Json> get ingredients => List<Json>.from(formula['ingredients'] ?? []);
  List<String> get unresolved => List<String>.from(formula['unresolved'] ?? []);

  bool get hasConflict =>
      findings.any((finding) => finding['kind'] == 'avoidance_conflict');

  /// The avoided names this was checked for, as the user typed them.
  List<String>? get checkedFor => data['checkedFor'] is List
      ? List<String>.from(data['checkedFor'] as List)
      : null;

  String get scoreLabel => formatScore(score);

  /// Source details fetched so far, kept with a saved snapshot for offline use.
  Json get evidenceDetails =>
      Json.from(data['evidenceDetails'] as Map? ?? const {});
}

/// What a result says for the ingredients that the user avoids today.
///
/// An answer holds only for the list it was made with. Once that has changed,
/// nothing is called clear until the product is checked again. Meanwhile the
/// new names are compared with the label here, which needs no connection.
class Reading {
  final AssessmentResult result;
  final List<String> avoided;
  Reading(this.result, SkinProfile profile)
    : avoided = profile.avoidIngredients;

  late final Set<String> _now = {for (final name in avoided) _words(name)};

  /// Results of earlier versions have the names only as the API writes them.
  late final Set<String> _before = {
    for (final name
        in result.checkedFor ??
            List<String>.from(
              (result.data['profile'] as Map?)?['avoidIngredients'] ?? [],
            ))
      _words(name),
  };

  /// Whether the list differs from the one this was checked for.
  late final bool changed =
      _now.length != _before.length || !_now.containsAll(_before);

  /// What to say about that; null if there is nothing to check for now.
  String? get change => !changed || avoided.isEmpty
      ? null
      : 'Your list ${result.checkedFor == null ? 'may have' : 'has'} changed';

  /// Whether [text], about an ingredient on the earlier list, still applies.
  bool _applies(String text) =>
      _now.containsAll(_before) || avoided.any((name) => _mentions(text, name));

  late final List<Json> _findings = [
    for (final finding in result.findings)
      if (_applies(finding['detail'] as String)) finding,
    for (final name in avoided)
      if (!_before.contains(_words(name))) ?_compare(name),
  ];

  /// What the label shows about an avoided [name] that was not checked.
  Json? _compare(String name) {
    final related = <String>[];
    for (final ingredient in result.ingredients) {
      final raw = ingredient['raw'] as String;
      final names = [raw, ?ingredient['name'] as String?];
      if (names.any((other) => _words(other) == _words(name))) {
        return {
          'kind': 'avoidance_conflict',
          'detail': _words(raw) == _words(name)
              ? '“$raw” is on this label, and you asked to avoid it.'
              : '“$raw” is on this label. It is another way to write “$name”, which you asked to avoid.',
          'ingredientId': ingredient['ingredientId'],
        };
      }
      if (names.any((other) => _mentions(other, name))) related.add('“$raw”');
    }
    return related.isEmpty
        ? null
        : {
            'kind': 'possible_avoidance',
            'detail':
                'You avoid “$name”. This label lists ${related.join(', ')}, which may be related or may be a different ingredient.',
          };
  }

  Set<String> _details(String kind) => {
    for (final finding in _findings)
      if (finding['kind'] == kind) finding['detail'] as String,
  };

  /// Corrections that may reveal an avoided ingredient. Older snapshots also
  /// repeat conflicts here, which their findings already describe.
  List<String> get suspected => [
    for (final text in result.explanation?['conflicts'] as List? ?? [])
      if (!(text as String).endsWith('matches an ingredient you avoid.') &&
          _applies(text))
        text,
  ];

  Verdict get verdict {
    if (_details('avoidance_conflict').isNotEmpty) return Verdict.avoid;
    if (_details('possible_avoidance').isNotEmpty || suspected.isNotEmpty) {
      return Verdict.check;
    }
    if (avoided.isEmpty) return Verdict.noList;
    if (change != null) return Verdict.changed;
    return result.unresolved.isEmpty &&
            _details('unresolved_preference').isEmpty
        ? Verdict.clear
        : Verdict.partial;
  }

  String get headline => switch (verdict) {
    Verdict.avoid => switch (result.ingredients.where(isAvoided).length) {
      > 1 && final number => 'Has $number ingredients you avoid',
      _ => 'Has an ingredient you avoid',
    },
    Verdict.check => 'May have something you avoid',
    Verdict.partial => 'Nothing you avoid was found',
    Verdict.changed => 'Check this again',
    Verdict.clear => 'Nothing you avoid is listed',
    Verdict.noList => count(result.ingredients.length, 'ingredient'),
  };

  /// The reasons for the headline, and what could not be checked.
  List<String> get reasons {
    final unresolved = result.unresolved;
    return [
      ..._details('avoidance_conflict'),
      ..._details('possible_avoidance'),
      ...suspected,
      ..._details('unresolved_preference'),
      if (change case final change?)
        '$change, so this check may not cover everything you avoid now.'
      else if (unresolved.isEmpty)
        'We recognized every name on this label.',
      if (unresolved.isNotEmpty)
        'We didn\'t recognize ${unresolved.length} of '
            '${count(result.ingredients.length, 'name')} on this label, so check '
            '${unresolved.length == 1 ? 'it' : 'those'} yourself.',
      if (result.status == 'outside_scope')
        'Rebound can\'t judge sun protection or medicines. Follow the '
            'directions on the product.',
    ];
  }

  /// Whether [ingredient] is one the findings say the user avoids.
  bool isAvoided(Json ingredient) => _findings.any(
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
}

final _betweenWords = RegExp(r'[^\p{L}\p{N}]+', unicode: true);

/// The words of a name, so that "Alcohol Denat." is also "alcohol denat".
String _words(String name) =>
    name.toLowerCase().replaceAll(_betweenWords, ' ').trim();

/// Whether [text] has the words of [name], also as the plural that the API uses
/// for a group, or a word that ends in the name of a group: "Parabens" covers
/// "Methylparaben".
bool _mentions(String text, String name) {
  final words = ' ${_words(text)} ';
  final wanted = _words(name);
  return words.contains(' $wanted ') ||
      words.contains(' ${wanted}s ') ||
      wanted.length > 4 &&
          wanted.endsWith('s') &&
          words.contains('${wanted.substring(0, wanted.length - 1)} ');
}
