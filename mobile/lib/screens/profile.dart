import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../app_state.dart';
import '../models.dart';

class ProfileScreen extends StatefulWidget {
  final bool embedded;
  const ProfileScreen({super.key, this.embedded = false});
  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  late String skinType;
  late Set<String> goals;
  late TextEditingController avoids;
  bool reactive = false;
  bool busy = false;
  @override
  void initState() {
    super.initState();
    final profile = context.read<AppState>().profile;
    skinType = profile.skinType;
    goals = profile.goals.toSet();
    avoids = TextEditingController(text: profile.avoidIngredients.join('\n'));
    reactive = profile.observations.any(
      (o) => o['kind'] == 'reactivity' && o['value'] == 'frequent',
    );
  }

  @override
  void dispose() {
    avoids.dispose();
    super.dispose();
  }

  Future<void> save() async {
    final avoidIngredients = avoids.text
        .split('\n')
        .map((v) => v.trim())
        .where((v) => v.isNotEmpty)
        .toSet()
        .toList();
    if (avoidIngredients.length > 40 ||
        avoidIngredients.any((name) => name.length > 100)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Use at most 40 ingredient names, each up to 100 characters.',
          ),
        ),
      );
      return;
    }
    setState(() => busy = true);
    try {
      final state = context.read<AppState>();
      final oldReactivity = state.profile.observations
          .where((o) => o['kind'] == 'reactivity' && o['value'] == 'frequent')
          .toList();
      await state.updateProfile(
        SkinProfile(
          skinType: skinType,
          goals: goals.toList()..sort(),
          avoidIngredients: avoidIngredients,
          observations: reactive
              ? [
                  oldReactivity.isNotEmpty
                      ? oldReactivity.first
                      : {
                          'kind': 'reactivity',
                          'value': 'frequent',
                          'source': 'self_report',
                          'observedAt': DateTime.now()
                              .toUtc()
                              .toIso8601String(),
                        },
                ]
              : [],
        ),
      );
      if (!mounted) return;
      if (!widget.embedded) {
        Navigator.pop(context, true);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Profile saved on this device.')),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not save your profile. Please retry.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> clear() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Clear your local data?'),
        content: const Text(
          'This removes your profile and all saved assessments from this device.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep data'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Clear data'),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    try {
      await context.read<AppState>().clear();
      if (mounted) {
        setState(() {
          skinType = 'unknown';
          goals = {};
          avoids.clear();
          reactive = false;
        });
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not clear local data. Please retry.'),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final body = ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(
          'Your skin, your context.',
          style: Theme.of(context).textTheme.headlineLarge,
        ),
        const SizedBox(height: 12),
        const Text(
          'Personalization is optional. Tell us what you know about your skin; we keep unknowns visible.',
        ),
        const SizedBox(height: 24),
        DropdownButtonFormField<String>(
          key: ValueKey(skinType),
          initialValue: skinType,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Skin type'),
          items: const [
            DropdownMenuItem(value: 'unknown', child: Text('Not sure')),
            DropdownMenuItem(value: 'normal', child: Text('Normal')),
            DropdownMenuItem(value: 'dry', child: Text('Dry')),
            DropdownMenuItem(value: 'oily', child: Text('Oily')),
            DropdownMenuItem(value: 'combination', child: Text('Combination')),
          ],
          onChanged: (value) => setState(() => skinType = value!),
        ),
        const SizedBox(height: 24),
        Text(
          'What would you like to understand?',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: goalLabels.entries
              .map(
                (e) => FilterChip(
                  label: Text(e.value),
                  selected: goals.contains(e.key),
                  onSelected: (value) => setState(() {
                    if (value) {
                      goals.add(e.key);
                    } else {
                      goals.remove(e.key);
                    }
                  }),
                ),
              )
              .toList(),
        ),
        const SizedBox(height: 16),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('My skin often feels reactive'),
          subtitle: const Text('A self-reported observation, not a diagnosis.'),
          value: reactive,
          onChanged: (value) => setState(() => reactive = value),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: avoids,
          minLines: 3,
          maxLines: 6,
          maxLength: 2000,
          decoration: const InputDecoration(
            labelText: 'Named ingredients you avoid',
            hintText:
                'One ingredient per line, e.g.\nFragrance\nPhenoxyethanol',
            alignLabelWithHint: true,
          ),
        ),
        const Text(
          'Use up to 40 ingredient names, one per line and up to 100 characters each. Unrecognized entries will need clarification, not be treated as absent.',
        ),
        const SizedBox(height: 20),
        FilledButton(
          onPressed: busy ? null : save,
          child: const Text('Save skin profile'),
        ),
        const SizedBox(height: 16),
        const Text(
          'Suitability estimates need reviewed evidence. They do not predict with certainty whether your skin will respond well.',
        ),
        if (widget.embedded) ...[
          const SizedBox(height: 24),
          TextButton.icon(
            onPressed: clear,
            icon: const Icon(Icons.delete_outline),
            label: const Text('Clear profile and saved assessments'),
          ),
        ],
      ],
    );
    return widget.embedded
        ? body
        : Scaffold(
            appBar: AppBar(title: const Text('Personalize')),
            body: SafeArea(child: body),
          );
  }
}
