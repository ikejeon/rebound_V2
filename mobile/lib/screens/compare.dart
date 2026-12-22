import 'package:flutter/material.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets.dart';
import 'result.dart';

class CompareScreen extends StatelessWidget {
  final List<AssessmentResult> results;
  const CompareScreen({super.key, required this.results});

  bool _same(Object? Function(AssessmentResult) value) =>
      results.map(value).toSet().length == 1;

  /// Numbers mean the same thing only under identical inputs and versions.
  bool get _comparable =>
      _same((r) => r.data['profileHash']) &&
      _same((r) => r.data['modelVersion']) &&
      _same((r) => r.data['evidenceVersion']) &&
      _same((r) => r.explanation?['knowledgeRevision']) &&
      _same((r) => r.goals.map((g) => g['goal']).join(','));

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Compare your products')),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(
          _comparable
              ? 'Same profile and assessment model. Missing scores remain unknown.'
              : 'These snapshots use different profiles, goals, or models. Reassess both before comparing numbers.',
        ),
        const SizedBox(height: 16),
        for (final result in results)
          SectionCard(
            padding: 20,
            children: [
              Text(result.name, style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 12),
              Text('Personal suitability: ${result.scoreLabel}'),
              if (result.hasConflict)
                const Text(
                  'Avoidance conflict present',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: ReboundColors.conflictText,
                  ),
                ),
              for (final goal in result.goals)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    '${goalLabels[goal['goal']]}: ${goal['score'] ?? 'Not established'}',
                  ),
                ),
              const SizedBox(height: 12),
              Text(
                '${result.formula['unresolved'].length} unresolved ingredient names',
              ),
              TextButton(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => ResultScreen(result: result, saved: true),
                  ),
                ),
                child: const Text('Read full assessment'),
              ),
            ],
          ),
      ],
    ),
  );
}
