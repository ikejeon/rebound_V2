import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../app_state.dart';
import 'compare.dart';
import 'result.dart';

class SavedScreen extends StatefulWidget {
  const SavedScreen({super.key});
  @override
  State<SavedScreen> createState() => _SavedScreenState();
}

class _SavedScreenState extends State<SavedScreen> {
  final Set<String> selected = {};
  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final choices = state.saved.where((s) => selected.contains(s.id)).toList();
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text('Your shelf', style: Theme.of(context).textTheme.headlineLarge),
        const SizedBox(height: 8),
        const Text(
          'Saved assessments are snapshots of the formula, profile, and evidence used at the time.',
        ),
        const SizedBox(height: 16),
        if (state.saved.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'Save your first assessment to keep it here, including when you are offline.',
              ),
            ),
          ),
        ...state.saved.map(
          (r) => Card(
            child: ListTile(
              leading: Checkbox(
                value: choices.contains(r),
                onChanged: (value) => setState(() {
                  if (value == true) {
                    if (choices.length < 2) selected.add(r.id);
                  } else {
                    selected.remove(r.id);
                  }
                }),
              ),
              title: Text(r.name),
              subtitle: Text(
                r.hasConflict
                    ? 'An avoidance conflict is listed'
                    : r.scoreLabel,
              ),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => ResultScreen(result: r, saved: true),
                ),
              ),
              trailing: IconButton(
                tooltip: 'Remove from saved',
                icon: const Icon(Icons.delete_outline),
                onPressed: () async {
                  await context.read<AppState>().remove(r.id);
                  if (mounted) setState(() => selected.remove(r.id));
                },
              ),
            ),
          ),
        ),
        if (state.saved.isNotEmpty)
          FilledButton(
            onPressed: choices.length != 2
                ? null
                : () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => CompareScreen(results: choices),
                    ),
                  ),
            child: Text('Compare ${choices.length} of 2 selected'),
          ),
      ],
    );
  }
}
