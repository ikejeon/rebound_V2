import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../app_state.dart';
import '../models.dart';
import '../widgets.dart';
import 'result.dart';

/// Shows what two saved products share and where they differ.
class CompareScreen extends StatelessWidget {
  final List<AssessmentResult> results;
  const CompareScreen({super.key, required this.results});

  bool _same(Object? Function(AssessmentResult) value) =>
      results.map(value).toSet().length == 1;

  /// Numbers mean the same thing only under identical inputs and versions.
  bool get _sameBasis =>
      _same((r) => r.data['profileHash']) &&
      _same((r) => r.data['modelVersion']) &&
      _same((r) => r.data['evidenceVersion']) &&
      _same((r) => r.goals.map((g) => g['goal']).join(','));

  /// Ingredient names by identity, so that "Aqua" and "Water" are one.
  static Map<String, String> _names(AssessmentResult result) => {
    for (final ingredient in result.ingredients)
      ingredient['ingredientId'] as String? ??
              (ingredient['raw'] as String).toLowerCase():
          ingredient['name'] as String? ?? ingredient['raw'] as String,
  };

  @override
  Widget build(BuildContext context) {
    final AppState(:saved, :profile) = context.watch<AppState>();
    final readings = [
      for (final result in results)
        Reading(
          // One of them can be checked again from here.
          saved.where((other) => other.id == result.id).firstOrNull ?? result,
          profile,
        ),
    ];
    final [first, second] = [for (final result in results) _names(result)];
    List<String> only(Map<String, String> one, Map<String, String> other) => [
      for (final MapEntry(:key, value: name) in one.entries)
        if (!other.containsKey(key)) name,
    ];
    final shared = [
      for (final MapEntry(:key, value: name) in first.entries)
        if (second.containsKey(key)) name,
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('Compare')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          children: [
            for (final reading in readings)
              _ProductCard(reading: reading, showScores: _sameBasis),
            if (readings.any((reading) => reading.change != null) ||
                (!_sameBasis && results.any((r) => r.score != null)))
              const Hint(
                'Your skin profile may have changed since these checks. Open each one and check it again to compare them fairly.',
              ),
            _Names('In both', shared, none: 'They share no ingredients.'),
            _Names('Only in ${results.first.name}', only(first, second)),
            _Names('Only in ${results.last.name}', only(second, first)),
          ],
        ),
      ),
    );
  }
}

class _ProductCard extends StatelessWidget {
  final Reading reading;
  final bool showScores;
  const _ProductCard({required this.reading, required this.showScores});
  @override
  Widget build(BuildContext context) {
    final result = reading.result;
    return Card(
      child: ListTile(
        contentPadding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        leading: VerdictBadge(reading.verdict),
        title: Text(result.name),
        titleTextStyle: Theme.of(context).textTheme.titleMedium,
        subtitle: Text(
          [
            reading.headline,
            if (reading.verdict != Verdict.noList)
              count(result.ingredients.length, 'ingredient'),
            if (result.unresolved.isNotEmpty)
              '${count(result.unresolved.length, 'name')} not recognized',
            if (showScores && result.score != null)
              'Suitability estimate: ${result.scoreLabel}',
            if (showScores)
              for (final goal in result.goals)
                if (goal['score'] case final int score)
                  '${goalLabels[goal['goal']]}: ${formatScore(score)}',
          ].join('\n'),
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute<void>(
            builder: (_) => ResultScreen(result: result, saved: true),
          ),
        ),
      ),
    );
  }
}

class _Names extends StatelessWidget {
  final String title;
  final List<String> names;
  final String none;
  const _Names(this.title, this.names, {this.none = 'Nothing else.'});
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Heading(title, hint: names.isEmpty ? null : '${names.length}'),
      SectionCard(children: [Text(names.isEmpty ? none : names.join(', '))]),
    ],
  );
}
