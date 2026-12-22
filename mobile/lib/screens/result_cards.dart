import 'package:flutter/material.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets.dart';

class SuitabilityCard extends StatelessWidget {
  final AssessmentResult result;
  const SuitabilityCard({super.key, required this.result});

  String get _explanation {
    if (result.hasConflict) {
      return 'Review the avoidance conflict below before considering any score.';
    }
    if (result.status == 'outside_scope') {
      return 'This product requires an assessment method outside the current scope.';
    }
    return result.score == null
        ? 'We show what is known and what is missing. An unavailable score is not a judgment about this product.'
        : 'An estimate under the reviewed model, not a guarantee of how your skin will respond.';
  }

  @override
  Widget build(BuildContext context) => SectionCard(
    color: ReboundColors.summary,
    padding: 22,
    children: [
      const Text('PERSONAL SUITABILITY'),
      const SizedBox(height: 8),
      Text(result.scoreLabel, style: Theme.of(context).textTheme.headlineLarge),
      const SizedBox(height: 10),
      Text(_explanation),
    ],
  );
}

class ExplanationCard extends StatelessWidget {
  final Json explanation;
  final ValueChanged<Json> onOpenSource;
  const ExplanationCard({
    super.key,
    required this.explanation,
    required this.onOpenSource,
  });

  @override
  Widget build(BuildContext context) {
    final sources = List<Json>.from(explanation['sources'] ?? []);
    final uncovered = List<String>.from(explanation['uncovered'] ?? []);
    Widget links(Object? ids) => SourceLinks(
      ids: List<String>.from(ids as List? ?? []),
      sources: sources,
      onOpen: onOpenSource,
    );
    return SectionCard(
      padding: 18,
      children: [
        Text('AI explanation', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        Text(explanation['summary'] as String),
        links(explanation['summarySourceIds']),
        const SizedBox(height: 8),
        const Text(
          'Generated from sources for this label and profile. It is not a reviewed suitability score.',
        ),
        for (final warning in List<String>.from(explanation['conflicts'] ?? []))
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              warning,
              style: const TextStyle(
                color: ReboundColors.conflictText,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        for (final claim in List<Json>.from(explanation['claims'] ?? [])) ...[
          const SizedBox(height: 12),
          Text(claim['text'] as String),
          links(claim['sourceIds']),
        ],
        if (uncovered.isNotEmpty)
          Text('Limited source coverage: ${uncovered.join(', ')}'),
        Text('Knowledge revision: ${explanation['knowledgeRevision']}'),
      ],
    );
  }
}

class ExplanationProgressCard extends StatelessWidget {
  const ExplanationProgressCard({super.key});
  @override
  Widget build(BuildContext context) => const Card(
    child: Padding(
      padding: EdgeInsets.all(18),
      child: Row(
        children: [
          SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          SizedBox(width: 12),
          Expanded(
            child: Text('Researching sources and writing your explanation…'),
          ),
        ],
      ),
    ),
  );
}

class FindingCard extends StatelessWidget {
  final Json finding;
  final ValueChanged<String> onOpenEvidence;
  const FindingCard({
    super.key,
    required this.finding,
    required this.onOpenEvidence,
  });
  @override
  Widget build(BuildContext context) {
    final conflict = finding['kind'] == 'avoidance_conflict';
    return SectionCard(
      color: conflict ? ReboundColors.conflict : null,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(conflict ? Icons.warning_amber_rounded : Icons.info_outline),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                finding['title'] as String,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(finding['detail'] as String),
        ..._evidenceLinks(finding, onOpenEvidence),
      ],
    );
  }
}

class GoalCard extends StatelessWidget {
  final Json goal;
  final ValueChanged<String> onOpenEvidence;
  const GoalCard({super.key, required this.goal, required this.onOpenEvidence});
  @override
  Widget build(BuildContext context) => SectionCard(
    children: [
      Text(
        '${goalLabels[goal['goal']] ?? goal['goal']} · ${formatScore(goal['score'] as int?)}',
        style: Theme.of(context).textTheme.titleMedium,
      ),
      const SizedBox(height: 8),
      Text(goal['reason'] as String),
      ..._evidenceLinks(goal, onOpenEvidence),
    ],
  );
}

Iterable<Widget> _evidenceLinks(Json item, ValueChanged<String> onOpen) =>
    List<String>.from(item['evidenceIds'] ?? []).map(
      (id) => TextButton(
        onPressed: () => onOpen(id),
        child: const Text('See supporting source'),
      ),
    );

class DeclarationCard extends StatelessWidget {
  final Json formula;
  const DeclarationCard({super.key, required this.formula});
  @override
  Widget build(BuildContext context) => Card(
    child: ExpansionTile(
      title: const Text('Ingredient declaration'),
      subtitle: Text(
        '${formula['ingredients'].length} label entries · ${formula['unresolved'].length} unresolved',
      ),
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: SelectableText(formula['rawText'] as String),
        ),
      ],
    ),
  );
}

class ProvenanceCard extends StatelessWidget {
  final AssessmentResult result;
  final ValueChanged<String> onOpenSource;
  const ProvenanceCard({
    super.key,
    required this.result,
    required this.onOpenSource,
  });
  @override
  Widget build(BuildContext context) {
    final formula = result.formula;
    final explanation = result.explanation;
    final sourceUrl = formula['sourceUrl'] as String?;
    return Card(
      child: ExpansionTile(
        title: const Text('Evidence and uncertainty'),
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Formula: ${formula['provenance'] == 'source_checked' ? 'Manufacturer source checked; label confirmation still matters' : 'Based on your label text'}',
                ),
                Text('Market: ${formula['market']}'),
                if (formula['retrievedAt'] != null)
                  Text('Source checked: ${formula['retrievedAt']}'),
                Text('Assessment model: ${result.data['modelVersion']}'),
                Text('Evidence version: ${result.data['evidenceVersion']}'),
                Text('Assessed: ${result.data['assessedAt']}'),
                if (explanation != null)
                  Text(
                    'AI model: ${explanation['model'] ?? 'unavailable'} · Prompt: ${explanation['promptVersion']}',
                  ),
                if (sourceUrl != null)
                  TextButton(
                    onPressed: () => onOpenSource(sourceUrl),
                    child: const Text('View formula source'),
                  ),
                const Text(
                  'Scientific evidence coverage is separate from ingredient-name recognition.',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
