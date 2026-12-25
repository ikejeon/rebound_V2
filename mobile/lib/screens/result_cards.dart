import 'package:flutter/material.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets.dart';

/// The answer to "is there anything in this that I avoid?".
class VerdictCard extends StatelessWidget {
  final Reading reading;
  final VoidCallback? onAddAvoided;
  final VoidCallback? onCheckAgain;
  const VerdictCard({
    super.key,
    required this.reading,
    required this.onAddAvoided,
    required this.onCheckAgain,
  });

  @override
  Widget build(BuildContext context) {
    final Reading(:result, :verdict) = reading;
    final tone = verdict.tone(context);
    final textTheme = Theme.of(context).textTheme;
    return Card(
      color: tone.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(verdict.icon, size: 30, color: tone.text),
                const SizedBox(width: 12),
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      reading.headline,
                      style: textTheme.headlineSmall?.copyWith(
                        color: tone.text,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            if (result.score != null) ...[
              const SizedBox(height: 12),
              Text(
                'Suitability estimate: ${result.scoreLabel}',
                style: textTheme.titleMedium?.copyWith(color: tone.text),
              ),
            ],
            for (final reason in reading.reasons) ...[
              const SizedBox(height: 10),
              Text(
                reason,
                style: textTheme.bodyMedium?.copyWith(color: tone.text),
              ),
            ],
            if (reading.change != null) ...[
              const SizedBox(height: 16),
              FilledButton(
                onPressed: onCheckAgain,
                child: const Text('Check again'),
              ),
            ],
            if (verdict == Verdict.noList) ...[
              const SizedBox(height: 16),
              FilledButton(
                onPressed: onAddAvoided,
                child: const Text('Add ingredients you avoid'),
              ),
              const SizedBox(height: 8),
              Text(
                'We\'ll check this product and every one after it.',
                style: textTheme.bodySmall?.copyWith(color: tone.text),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Offers an AI explanation, and says who receives what before it is asked for.
class ExplanationOffer extends StatelessWidget {
  final String? error;
  final VoidCallback? onRequest;
  const ExplanationOffer({
    super.key,
    required this.error,
    required this.onRequest,
  });
  @override
  Widget build(BuildContext context) => SectionCard(
    children: [
      if (error case final error?)
        ErrorText(error)
      else ...[
        const Text(aiDisclosure),
        const SizedBox(height: 14),
      ],
      OutlinedButton.icon(
        onPressed: onRequest,
        icon: const Icon(Icons.auto_awesome_outlined),
        label: Text(error == null ? 'Explain the ingredients' : 'Try again'),
      ),
    ],
  );
}

/// The AI explanation: a summary, then what is known about each ingredient.
class ExplanationCard extends StatelessWidget {
  final Json explanation;

  /// Whether it was written for another check of this product.
  final bool isEarlier;
  const ExplanationCard({
    super.key,
    required this.explanation,
    required this.isEarlier,
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final sources = List<Json>.from(explanation['sources'] ?? []);
    final uncovered = List<String>.from(explanation['uncovered'] ?? []);
    final byIngredient = <String, List<Json>>{};
    for (final claim in List<Json>.from(explanation['claims'] ?? [])) {
      (byIngredient[claim['ingredient'] as String? ?? ''] ??= []).add(claim);
    }
    List<String> ids(Object? raw) => List<String>.from(raw as List? ?? []);
    return SectionCard(
      children: [
        if (isEarlier) ...[
          const Hint(
            'Written for an earlier check. It may not fit your profile today.',
          ),
          const SizedBox(height: 10),
        ],
        Text(explanation['summary'] as String, style: textTheme.bodyLarge),
        SourcesButton(
          ids: ids(explanation['summarySourceIds']),
          sources: sources,
        ),
        for (final MapEntry(key: ingredient, value: claims)
            in byIngredient.entries) ...[
          const Divider(height: 28),
          if (ingredient.isNotEmpty) ...[
            Text(ingredient, style: textTheme.titleMedium),
            const SizedBox(height: 4),
          ],
          for (final claim in claims)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(claim['text'] as String),
            ),
          SourcesButton(
            ids: [for (final claim in claims) ...ids(claim['sourceIds'])],
            sources: sources,
          ),
        ],
        const Divider(height: 28),
        if (uncovered.isNotEmpty) ...[
          Hint('We found nothing reliable yet for ${uncovered.join(', ')}.'),
          const SizedBox(height: 8),
        ],
        const Hint(
          'Written by AI from the linked sources, and not checked by a person. It can be wrong.',
        ),
      ],
    );
  }
}

class GoalCard extends StatelessWidget {
  final Json goal;
  final ValueChanged<List<String>> onShowEvidence;
  const GoalCard({super.key, required this.goal, required this.onShowEvidence});
  @override
  Widget build(BuildContext context) => SectionCard(
    children: [
      Text(
        '${goalLabels[goal['goal']] ?? goal['goal']} · ${formatScore(goal['score'] as int?)}',
        style: Theme.of(context).textTheme.titleMedium,
      ),
      const SizedBox(height: 8),
      Text(goal['reason'] as String),
      _EvidenceButton(goal['evidenceIds'], onShowEvidence),
    ],
  );
}

class _EvidenceButton extends StatelessWidget {
  final Object? ids;
  final ValueChanged<List<String>> onShow;
  const _EvidenceButton(this.ids, this.onShow);
  @override
  Widget build(BuildContext context) {
    final ids = List<String>.from(this.ids as List? ?? []);
    if (ids.isEmpty) return const SizedBox.shrink();
    return Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        style: TextButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 4),
        ),
        onPressed: () => onShow(ids),
        icon: const Icon(Icons.menu_book_outlined, size: 18),
        label: Text(count(ids.length, 'source')),
      ),
    );
  }
}

/// The label in its own order. A long list starts with its first entries and
/// any that need attention.
class IngredientList extends StatefulWidget {
  final Reading reading;
  final ValueChanged<String>? onAvoid;
  const IngredientList({
    super.key,
    required this.reading,
    required this.onAvoid,
  });
  @override
  State<IngredientList> createState() => _IngredientListState();
}

class _IngredientListState extends State<IngredientList> {
  static const _shortened = 10;
  bool all = false;

  @override
  Widget build(BuildContext context) {
    final reading = widget.reading;
    final result = reading.result;
    final ingredients = result.ingredients;
    final unresolved = result.unresolved.toSet();
    final rows = [
      for (final (index, ingredient) in ingredients.indexed)
        (
          number: index + 1,
          ingredient: ingredient,
          avoided: reading.isAvoided(ingredient),
          unknown: unresolved.contains(ingredient['raw']),
        ),
    ];
    final long = ingredients.length > _shortened + 3;
    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final row in rows)
            if (all ||
                !long ||
                row.number <= _shortened ||
                row.avoided ||
                row.unknown)
              _IngredientRow(
                number: row.number,
                ingredient: row.ingredient,
                avoided: row.avoided,
                unknown: row.unknown,
                onAvoid: widget.onAvoid,
              ),
          if (long)
            TextButton(
              onPressed: () => setState(() => all = !all),
              child: Text(all ? 'Show fewer' : 'Show all ${rows.length}'),
            ),
        ],
      ),
    );
  }
}

class _IngredientRow extends StatelessWidget {
  final int number;
  final Json ingredient;
  final bool avoided;
  final bool unknown;
  final ValueChanged<String>? onAvoid;
  const _IngredientRow({
    required this.number,
    required this.ingredient,
    required this.avoided,
    required this.unknown,
    required this.onAvoid,
  });

  static String _plain(String name) => name
      .toLowerCase()
      .replaceAll(RegExp(r'\([^()]*\)'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ');

  @override
  Widget build(BuildContext context) {
    final tones = ReboundTones.of(context);
    final raw = ingredient['raw'] as String;
    final name = ingredient['name'] as String? ?? raw;
    final note = avoided
        ? 'You avoid this'
        : unknown
        ? 'Not recognized'
        : !_plain(raw).contains(_plain(name))
        ? 'Also called $name'
        : null;
    final tone = avoided
        ? tones.avoid
        : unknown
        ? tones.check
        : null;
    return ListTile(
      dense: true,
      tileColor: avoided ? tones.avoid.surface : null,
      minLeadingWidth: 24,
      leading: Text(
        '$number',
        style: Theme.of(
          context,
        ).textTheme.bodySmall?.copyWith(color: tone?.text),
      ),
      title: Text(
        raw,
        style: Theme.of(
          context,
        ).textTheme.bodyMedium?.copyWith(color: avoided ? tone?.text : null),
      ),
      subtitle: note == null
          ? null
          : Text(
              note,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: tone?.text),
            ),
      trailing: tone == null
          ? null
          : Icon(
              avoided ? Verdict.avoid.icon : Verdict.check.icon,
              size: 20,
              color: tone.text,
            ),
      onTap: avoided || onAvoid == null ? null : () => onAvoid!(name),
    );
  }
}

/// Everything about how the result was made, for those who want it.
class AboutResultCard extends StatelessWidget {
  final AssessmentResult result;
  final ValueChanged<List<String>> onShowEvidence;
  const AboutResultCard({
    super.key,
    required this.result,
    required this.onShowEvidence,
  });
  @override
  Widget build(BuildContext context) {
    final formula = result.formula;
    final explanation = result.explanation;
    final textTheme = Theme.of(context).textTheme;
    final productPage = formula['sourceUrl'] as String?;
    final notes = result.findings.where(
      (finding) => const {
        'evidence_limit',
        'review_pending',
        'confirmation_required',
      }.contains(finding['kind']),
    );
    return Card(
      child: ExpansionTile(
        title: const Text('About this result'),
        childrenPadding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final note in notes) ...[
            Text(note['title'] as String, style: textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(note['detail'] as String),
            _EvidenceButton(note['evidenceIds'], onShowEvidence),
            const SizedBox(height: 14),
          ],
          Text('The label text we checked', style: textTheme.titleMedium),
          const SizedBox(height: 4),
          SelectableText(
            formula['rawText'] as String,
            style: textTheme.bodyMedium,
          ),
          if (productPage != null)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                ),
                onPressed: () => openPage(context, productPage),
                icon: const Icon(Icons.open_in_new, size: 18),
                label: const Text('Product page'),
              ),
            ),
          const SizedBox(height: 14),
          Hint(
            [
              if (formatDate(result.data['assessedAt']) case final date?)
                'Checked $date',
              if (formatDate(formula['retrievedAt']) case final date?)
                'List read from the maker\'s website $date',
              'Names ${formula['normalizationVersion'] ?? 'unknown'}',
              'Method ${result.data['modelVersion'] ?? 'unknown'}',
              if (explanation?['model'] case final String model)
                'AI $model, ${explanation?['promptVersion']}',
            ].join('\n'),
          ),
        ],
      ),
    );
  }
}
