import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../app_state.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets.dart';
import 'compare.dart';
import 'formula.dart';
import 'result.dart';

class SavedScreen extends StatefulWidget {
  const SavedScreen({super.key});
  @override
  State<SavedScreen> createState() => _SavedScreenState();
}

class _SavedScreenState extends State<SavedScreen> {
  /// The products chosen so far while comparing; null otherwise.
  List<AssessmentResult>? chosen;

  void open(AssessmentResult result) => Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => ResultScreen(result: result, saved: true),
    ),
  );

  void choose(AssessmentResult result) {
    final now = [
      ...chosen!.where((other) => other.id != result.id),
      if (!chosen!.any((other) => other.id == result.id)) result,
    ];
    setState(() => chosen = now.length == 2 ? null : now);
    if (now.length == 2) {
      Navigator.push(
        context,
        MaterialPageRoute<void>(builder: (_) => CompareScreen(results: now)),
      );
    }
  }

  Future<void> remove(AssessmentResult result) async {
    final undo = await context.read<AppState>().remove(result.id);
    if (!mounted) return;
    showMessage(
      context,
      '${result.name} was removed.',
      action: SnackBarAction(label: 'Undo', onPressed: undo),
    );
  }

  @override
  Widget build(BuildContext context) {
    final saved = context.watch<AppState>().saved;
    final comparing = chosen != null && saved.length > 1;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
      children: [
        Text(
          'Saved products',
          style: Theme.of(context).textTheme.headlineLarge,
        ),
        const SizedBox(height: 8),
        if (saved.isEmpty)
          const _NothingSaved()
        else
          const Text('These open without a connection.'),
        const SizedBox(height: 16),
        if (saved.length > 1) ...[
          if (comparing)
            Row(
              children: [
                Expanded(
                  child: Text(
                    chosen!.isEmpty
                        ? 'Choose two products.'
                        : 'Choose one more.',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                TextButton(
                  onPressed: () => setState(() => chosen = null),
                  child: const Text('Cancel'),
                ),
              ],
            )
          else
            OutlinedButton.icon(
              onPressed: () => setState(() => chosen = []),
              icon: const Icon(Icons.compare_arrows),
              label: const Text('Compare two products'),
            ),
          const SizedBox(height: 16),
        ],
        for (final result in saved)
          _SavedCard(
            key: ValueKey(result.id),
            result: result,
            chosen: comparing
                ? chosen!.any((other) => other.id == result.id)
                : null,
            onTap: () => comparing ? choose(result) : open(result),
            onRemove: () => remove(result),
          ),
      ],
    );
  }
}

class _NothingSaved extends StatelessWidget {
  const _NothingSaved();
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 12),
    child: Column(
      children: [
        CircleAvatar(
          radius: 36,
          backgroundColor: ReboundTones.of(context).neutral.surface,
          foregroundColor: ReboundTones.of(context).neutral.text,
          child: const Icon(Icons.bookmark_border, size: 32),
        ),
        const SizedBox(height: 20),
        Text(
          'Nothing saved yet',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 8),
        const Text(
          'Check a product and save the result. You can then open it in the shop without a connection, or compare it with another.',
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 20),
        FilledButton(
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute<void>(builder: (_) => const FormulaScreen()),
          ),
          child: const Text('Check a product'),
        ),
      ],
    ),
  );
}

class _SavedCard extends StatelessWidget {
  final AssessmentResult result;

  /// Whether this product is chosen while comparing; null otherwise.
  final bool? chosen;
  final VoidCallback onTap;
  final VoidCallback onRemove;
  const _SavedCard({
    super.key,
    required this.result,
    required this.chosen,
    required this.onTap,
    required this.onRemove,
  });
  @override
  Widget build(BuildContext context) => Card(
    child: ListTile(
      contentPadding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
      leading: VerdictBadge(result.verdict),
      title: Text(result.name),
      titleTextStyle: Theme.of(context).textTheme.titleMedium,
      subtitle: Text(
        [result.headline, ?formatDate(result.data['assessedAt'])].join('\n'),
      ),
      onTap: onTap,
      trailing: switch (chosen) {
        null => IconButton(
          tooltip: 'Remove ${result.name}',
          icon: const Icon(Icons.delete_outline),
          onPressed: onRemove,
        ),
        final chosen => Checkbox(value: chosen, onChanged: (_) => onTap()),
      },
    ),
  );
}
