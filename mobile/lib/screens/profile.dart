import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../api.dart';
import '../app_state.dart';
import '../label_text.dart';
import '../models.dart';
import '../widgets.dart';

/// Edits the skin profile. Every change is stored as it is made.
class ProfileScreen extends StatefulWidget {
  /// Whether this is a tab of the home screen instead of a page of its own.
  final bool embedded;
  const ProfileScreen({super.key, this.embedded = false});
  @override
  State<ProfileScreen> createState() => ProfileScreenState();
}

class ProfileScreenState extends State<ProfileScreen> {
  /// The name of an ingredient to avoid that is being typed.
  final typed = TextEditingController();

  @override
  void dispose() {
    typed.dispose();
    super.dispose();
  }

  static bool _isReactive(Json observation) =>
      observation['kind'] == 'reactivity' && observation['value'] == 'frequent';

  /// Applies [change] to the current profile, which can be newer than the one
  /// that is on the screen. Returns whether it is stored.
  Future<bool> _update(
    BuildContext context,
    SkinProfile Function(SkinProfile profile) change,
  ) async {
    final state = context.read<AppState>();
    try {
      await state.updateProfile(change(state.profile));
      return true;
    } catch (_) {
      if (context.mounted) {
        showMessage(context, 'That change couldn\'t be saved. Try again.');
      }
      return false;
    }
  }

  /// Adds [names] to the avoided ingredients, and returns whether that worked.
  Future<bool> _avoid(List<String> names) async {
    final updated = context.read<AppState>().profile.avoiding(names);
    if (updated == null) {
      showMessage(
        context,
        'You can list up to ${SkinProfile.maxAvoided} ingredients, each up to ${SkinProfile.maxNameLength} characters long.',
      );
      return false;
    }
    return _update(context, (_) => updated);
  }

  /// Adds a name that was typed but not added, and says so. Returns whether the
  /// user can leave; a name that is refused stays to be corrected.
  Future<bool> finish() async {
    final names = splitNames(typed.text);
    if (names.isEmpty) return true;
    final state = context.read<AppState>();
    final before = {...state.profile.avoidIngredients};
    if (!await _avoid(names) || !mounted) return false;
    setState(typed.clear);
    final added = {...state.profile.avoidIngredients}.difference(before);
    if (added.isNotEmpty) {
      showMessage(
        context,
        '${added.join(', ')} ${added.length == 1 ? 'was' : 'were'} added to the ingredients you avoid.',
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () => state.updateProfile(
            state.profile.copyWith(
              avoidIngredients: [
                for (final name in state.profile.avoidIngredients)
                  if (!added.contains(name)) name,
              ],
            ),
          ),
        ),
      );
    }
    return true;
  }

  Future<void> _leave() async {
    if (!await finish() || !mounted) return;
    // A second tap can have closed this page while the name was stored.
    if (ModalRoute.of(context)!.isCurrent) Navigator.pop(context);
  }

  Future<void> _clear(BuildContext context) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete everything?'),
        content: const Text(
          'This deletes your skin profile, all saved products and unfinished lists from this phone. It can\'t be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (yes != true || !context.mounted) return;
    try {
      await context.read<AppState>().clear();
      // Leaving the page would store it again.
      if (mounted) setState(typed.clear);
      if (context.mounted) showMessage(context, 'Everything was deleted.');
    } catch (_) {
      if (context.mounted) {
        showMessage(context, 'Your data couldn\'t be deleted. Try again.');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final profile = context.watch<AppState>().profile;
    final body = ListView(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
      children: [
        Text('Your skin', style: Theme.of(context).textTheme.headlineLarge),
        const SizedBox(height: 8),
        const Text(
          'Tell us what to look out for. Everything here is optional and is saved on this phone as you go.',
        ),
        const Heading(
          'Ingredients you avoid',
          hint: 'We\'ll tell you when a label lists one of them.',
        ),
        AvoidedIngredients(
          names: profile.avoidIngredients,
          input: typed,
          onAdd: _avoid,
          onRemove: (name) => _update(
            context,
            (profile) => profile.copyWith(
              avoidIngredients: [
                for (final other in profile.avoidIngredients)
                  if (other != name) other,
              ],
            ),
          ),
        ),
        const Heading('Skin type'),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final MapEntry(:key, value: label) in skinTypeLabels.entries)
              ChoiceChip(
                label: Text(label),
                selected: profile.skinType == key,
                onSelected: (_) =>
                    _update(context, (now) => now.copyWith(skinType: key)),
              ),
          ],
        ),
        const SizedBox(height: 8),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('My skin often reacts to products'),
          value: profile.observations.any(_isReactive),
          onChanged: (reactive) => _update(
            context,
            (profile) => profile.copyWith(
              observations: [
                if (reactive)
                  {
                    'kind': 'reactivity',
                    'value': 'frequent',
                    'source': 'self_report',
                    'observedAt': DateTime.now().toUtc().toIso8601String(),
                  },
              ],
            ),
          ),
        ),
        const Heading(
          'What you care about',
          hint: 'AI explanations focus on these.',
        ),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final MapEntry(:key, value: label) in goalLabels.entries)
              FilterChip(
                label: Text(label),
                selected: profile.goals.contains(key),
                onSelected: (selected) => _update(
                  context,
                  (profile) => profile.copyWith(
                    goals: [
                      for (final goal in profile.goals)
                        if (goal != key) goal,
                      if (selected) key,
                    ]..sort(),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 32),
        if (widget.embedded)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => _clear(context),
              icon: const Icon(Icons.delete_outline),
              label: const Text('Delete my profile and saved products'),
            ),
          )
        else
          FilledButton(onPressed: _leave, child: const Text('Done')),
      ],
    );
    return widget.embedded
        ? body
        : ValueListenableBuilder(
            valueListenable: typed,
            builder: (context, value, page) => PopScope(
              canPop: value.text.trim().isEmpty,
              onPopInvokedWithResult: (popped, _) {
                if (!popped) _leave();
              },
              child: page!,
            ),
            child: Scaffold(
              appBar: AppBar(),
              body: SafeArea(child: body),
            ),
          );
  }
}

/// The avoided ingredients as chips, and a field that suggests names to add.
class AvoidedIngredients extends StatefulWidget {
  final List<String> names;
  final TextEditingController input;

  /// Whether the names were accepted.
  final Future<bool> Function(List<String> names) onAdd;
  final ValueChanged<String> onRemove;
  const AvoidedIngredients({
    super.key,
    required this.names,
    required this.input,
    required this.onAdd,
    required this.onRemove,
  });
  @override
  State<AvoidedIngredients> createState() => _AvoidedIngredientsState();
}

class _AvoidedIngredientsState extends State<AvoidedIngredients> {
  static const _common = [
    'Fragrance',
    'Parabens',
    'Sulfates',
    'Silicones',
    'Alcohol Denat.',
    'Retinol',
    'Retinoids',
    'Formaldehyde releasers',
  ];
  TextEditingController get input => widget.input;
  final focus = FocusNode();
  Timer? waiting;
  List<String> suggestions = const [];

  @override
  void dispose() {
    waiting?.cancel();
    focus.dispose();
    super.dispose();
  }

  void onChanged(String text) {
    waiting?.cancel();
    final typed = text.trim();
    if (typed.length < 2) {
      setState(() => suggestions = const []);
      return;
    }
    setState(() {}); // Shows how to add what has been typed.
    waiting = Timer(const Duration(milliseconds: 250), () => suggest(typed));
  }

  /// Suggestions only save typing, so a failed request is not reported.
  Future<void> suggest(String typed) async {
    List<String> found;
    try {
      found = await context.read<ReboundApi>().suggestIngredients(typed);
    } on ApiFailure {
      found = const [];
    }
    if (mounted && input.text.trim() == typed) {
      setState(() => suggestions = found);
    }
  }

  Future<void> add(List<String> names) async {
    if (names.isEmpty || !await widget.onAdd(names) || !mounted) return;
    waiting?.cancel();
    setState(() {
      input.clear();
      suggestions = const [];
    });
  }

  @override
  Widget build(BuildContext context) {
    final listed = {for (final name in widget.names) name.toLowerCase()};
    final offers = [
      for (final name in input.text.trim().isEmpty ? _common : suggestions)
        if (!listed.contains(name.toLowerCase())) name,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.names.isNotEmpty) ...[
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final name in widget.names)
                InputChip(
                  label: Text(name),
                  onDeleted: () => widget.onRemove(name),
                  deleteButtonTooltipMessage: 'Stop avoiding $name',
                ),
            ],
          ),
          const SizedBox(height: 8),
        ],
        TextField(
          key: const Key('avoid-input'),
          controller: input,
          focusNode: focus,
          autocorrect: false,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.done,
          onChanged: onChanged,
          onSubmitted: (text) {
            add(splitNames(text));
            focus.requestFocus();
          },
          decoration: InputDecoration(
            labelText: 'Add an ingredient',
            helperText: input.text.trim().isEmpty
                ? null
                : 'Choose a name below, or press + to add yours.',
            helperMaxLines: 2,
            suffixIcon: IconButton(
              tooltip: 'Add',
              icon: const Icon(Icons.add),
              onPressed: () => add(splitNames(input.text)),
            ),
          ),
        ),
        if (offers.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final name in offers)
                ActionChip(
                  avatar: const Icon(Icons.add, size: 18),
                  label: Text(name),
                  onPressed: () => add([name]),
                ),
            ],
          ),
        ],
      ],
    );
  }
}
