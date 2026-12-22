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
  'unknown': 'Choose a category',
  'cleanser': 'Cleanser',
  'moisturizer': 'Moisturizer',
  'serum': 'Serum',
  'essence': 'Essence',
  'toner': 'Toner',
  'face_oil': 'Face oil',
  'mask': 'Mask',
  'sunscreen': 'Sunscreen',
  'drug': 'Drug / acne treatment',
};

const useTypeLabels = <String, String>{
  'unknown': 'Choose how it is used',
  'leave_on': 'Leave on the skin',
  'rinse_off': 'Rinse off',
};
const skinTypeLabels = <String, String>{
  'unknown': 'Not sure',
  'normal': 'Normal',
  'dry': 'Dry',
  'oily': 'Oily',
  'combination': 'Combination',
};

/// A missing score is never shown as zero.
String formatScore(int? score) =>
    score == null ? 'Not established' : '$score / 100';

class SkinProfile {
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
  bool get hasConflict =>
      findings.any((f) => f['kind'] == 'avoidance_conflict') ||
      (explanation?['conflicts'] as List? ?? []).isNotEmpty;
  String get scoreLabel => formatScore(score);

  /// Source details fetched so far, kept with a saved snapshot for offline use.
  Json get evidenceDetails =>
      Json.from(data['evidenceDetails'] as Map? ?? const {});
}
