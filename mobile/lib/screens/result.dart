import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../api.dart';
import '../app_state.dart';
import '../models.dart';
import '../widgets.dart';
import 'profile.dart';
import 'result_cards.dart';

class ResultScreen extends StatefulWidget {
  final AssessmentResult result;
  final bool saved;
  final Json? draft;
  final SkinProfile? requestProfile;
  final bool requestAi;
  const ResultScreen({
    super.key,
    required this.result,
    this.saved = false,
    this.draft,
    this.requestProfile,
    this.requestAi = false,
  });
  @override
  State<ResultScreen> createState() => _ResultScreenState();
}

class _ResultScreenState extends State<ResultScreen> {
  late AssessmentResult result = AssessmentResult(
    Json.from(widget.result.data),
  );
  late bool saved = widget.saved;

  /// Whether this result differs from the saved one.
  bool changed = false;
  bool renamed = false;
  bool busy = false;
  bool aiBusy = false;
  int generation = 0;
  String? aiError;

  /// What [result] was made from; null for a saved one, which can be old.
  ({Json draft, SkinProfile profile})? request;

  @override
  void initState() {
    super.initState();
    if (saved) {
      // It keeps its place on the shelf whatever changes in it.
      result.data['snapshotId'] = result.id;
    } else {
      request = (
        draft: widget.draft ?? currentDraft(),
        profile: widget.requestProfile ?? context.read<AppState>().profile,
      );
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      fetchEvidence();
      if (widget.requestAi) explain();
    });
  }

  Json currentDraft() {
    final f = result.formula;
    return {
      'formulaId': f['formulaId'],
      'labelName': f['name'],
      'ingredientsText': f['rawText'],
      'category': f['category'],
      'useType': f['useType'],
      'confirmed': f['confirmed'],
      'market': f['market'],
    };
  }

  Future<void> explain() async {
    final (:draft, :profile) = request!;
    final currentGeneration = ++generation;
    final assessmentId = result.coreId;
    setState(() {
      aiBusy = true;
      aiError = null;
    });
    try {
      final explanation = await context.read<ReboundApi>().explain(
        draft,
        profile,
      );
      if (mounted &&
          currentGeneration == generation &&
          assessmentId == result.coreId &&
          explanation['assessmentId'] == assessmentId) {
        setState(() {
          if (explanation['status'] == 'unavailable') {
            aiError = explanation['summary'] as String;
          } else {
            result.data['explanation'] = explanation;
            changed = true;
          }
        });
      }
    } catch (e) {
      if (mounted && currentGeneration == generation) {
        setState(() => aiError = '$e');
      }
    } finally {
      if (mounted && currentGeneration == generation) {
        setState(() => aiBusy = false);
      }
    }
  }

  /// Checks the same label again with the current profile and data. Nothing goes
  /// to the AI service unless the user has [requestExplanation] just now.
  Future<void> refresh({bool requestExplanation = false}) async {
    generation++;
    final next = (
      draft: currentDraft(),
      profile: context.read<AppState>().profile,
    );
    setState(() {
      busy = true;
      aiBusy = false;
      aiError = null;
    });
    try {
      final updated = await context.read<ReboundApi>().assess(
        next.draft,
        next.profile,
      );
      if (!mounted) return;
      if (result.data['snapshotId'] case final String id) {
        updated.data['snapshotId'] = id;
      }
      if (result.explanation case final earlier?) {
        updated.data['explanation'] = {
          ...earlier,
          'conflicts': Reading(result, next.profile).suspected,
          'fromEarlierCheck': true,
        };
      }
      setState(() {
        request = next;
        result = updated;
        changed = true;
      });
      fetchEvidence();
      if (requestExplanation) explain();
    } catch (e) {
      if (mounted) showMessage(context, '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  /// Only a check with the current profile is explained.
  void requestExplanation() =>
      identical(request?.profile, context.read<AppState>().profile)
      ? explain()
      : refresh(requestExplanation: true);

  Future<void> personalize() async {
    final state = context.read<AppState>();
    final before = state.profile;
    await Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => const ProfileScreen()),
    );
    if (mounted && !identical(before, state.profile)) await refresh();
  }

  Future<void> avoid(String name) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Avoid $name?'),
        content: const Text(
          'We\'ll tell you whenever a label lists it. You can change this under “Your skin”.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Avoid it'),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    final state = context.read<AppState>();
    final updated = state.profile.avoiding([name]);
    if (updated == null) {
      showMessage(context, 'Your list of avoided ingredients is full.');
      return;
    }
    try {
      await state.updateProfile(updated);
      if (mounted) await refresh();
    } catch (_) {
      if (mounted) {
        showMessage(context, 'That change couldn\'t be saved. Try again.');
      }
    }
  }

  /// Asks for a name; null when the user cancels or leaves it empty.
  Future<String?> askName({String current = ''}) async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _NameDialog(current: current),
    );
    return name == null || name.isEmpty ? null : name;
  }

  Future<void> rename() async {
    final name = await askName(current: result.name);
    if (name == null || name == result.name || !mounted) return;
    setState(() {
      result.data['formula'] = {...result.formula, 'name': name};
      renamed = changed = true;
    });
  }

  Future<void> save() async {
    final state = context.read<AppState>();
    // A photographed label has no name, and would be hard to find again.
    if (!saved && widget.draft?['labelName'] == '' && !renamed) {
      final name = await askName();
      if (!mounted) return;
      if (name != null) {
        result.data['formula'] = {...result.formula, 'name': name};
      }
    }
    if (!saved) result.data['snapshotId'] = state.idFor(result);
    try {
      await state.save(result);
      if (!mounted) return;
      setState(() {
        saved = true;
        changed = false;
      });
      showMessage(context, 'Saved on this phone.');
    } catch (_) {
      if (mounted) {
        showMessage(context, 'This couldn\'t be saved. Try again.');
      }
    }
  }

  /// Loads the sources behind this result so that they can be read offline.
  Future<void> fetchEvidence() async {
    final api = context.read<ReboundApi>();
    final target = result;
    final ids = {
      for (final item in [...target.findings, ...target.goals])
        ...List<String>.from(item['evidenceIds'] ?? []),
    }.difference(target.evidenceDetails.keys.toSet());
    for (final id in ids) {
      try {
        final evidence = await api.evidence(id);
        target.data['evidenceDetails'] = {
          ...target.evidenceDetails,
          id: evidence,
        };
      } on ApiFailure {
        // The result is useful without it, and opening it tries again.
      }
    }
    if (mounted && ids.isNotEmpty) setState(() {});
  }

  Future<void> showEvidence(List<String> ids) async {
    if (!ids.every(result.evidenceDetails.containsKey)) await fetchEvidence();
    if (!mounted) return;
    final found = [
      for (final id in ids)
        if (result.evidenceDetails[id] case final Map evidence)
          <String, dynamic>{
            'title': evidence['title'],
            'url': evidence['url'],
            'excerpt': evidence['summary'],
          },
    ];
    if (found.isEmpty) {
      showMessage(context, 'This source couldn\'t be loaded. Try again.');
    } else {
      await showSources(context, found);
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final reading = Reading(result, context.watch<AppState>().profile);
    final explanation = result.explanation?['status'] == 'unavailable'
        ? null
        : result.explanation;
    final explained =
        explanation != null && result.isExplained && !reading.changed;
    final checked = formatDate(result.data['assessedAt']);
    final scoredGoals = result.goals.where((goal) => goal['score'] != null);
    return Scaffold(
      appBar: AppBar(title: const Text('Your result')),
      bottomNavigationBar: saved && !changed
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                child: FilledButton.icon(
                  onPressed: busy ? null : save,
                  icon: const Icon(Icons.bookmark_border),
                  label: Text(saved ? 'Save changes' : 'Save this result'),
                ),
              ),
            ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          children: [
            if (result.brand.isNotEmpty) Hint(result.brand),
            Row(
              children: [
                Expanded(
                  child: Text(result.name, style: textTheme.headlineSmall),
                ),
                if (result.formula['formulaId'] == null)
                  IconButton(
                    tooltip: 'Change the name',
                    icon: const Icon(Icons.edit_outlined),
                    onPressed: busy ? null : rename,
                  ),
              ],
            ),
            if (saved && !changed && checked != null) ...[
              const SizedBox(height: 4),
              Hint('Saved · checked $checked'),
            ],
            const SizedBox(height: 16),
            if (busy)
              const Padding(
                padding: EdgeInsets.only(bottom: 16),
                child: Working('Checking again…'),
              ),
            VerdictCard(
              reading: reading,
              onAddAvoided: busy ? null : personalize,
              onCheckAgain: busy ? null : refresh,
            ),
            const Heading('What the ingredients do'),
            if (aiBusy)
              const SectionCard(
                children: [
                  Working(
                    'Reading trusted sources and writing. This can take up to a minute.',
                  ),
                ],
              )
            else if (!explained)
              ExplanationOffer(
                error: aiError,
                onRequest: busy ? null : requestExplanation,
              ),
            if (explanation != null)
              ExplanationCard(explanation: explanation, isEarlier: !explained),
            if (scoredGoals.isNotEmpty) ...[
              const Heading('Your goals'),
              for (final goal in scoredGoals)
                GoalCard(goal: goal, onShowEvidence: showEvidence),
            ],
            Heading(
              'All ${count(result.ingredients.length, 'ingredient')}',
              hint: 'In the order of the label. Tap one to avoid it.',
            ),
            IngredientList(reading: reading, onAvoid: busy ? null : avoid),
            const SizedBox(height: 8),
            AboutResultCard(result: result, onShowEvidence: showEvidence),
            const SizedBox(height: 12),
            OutlinedButton(
              onPressed: busy ? null : personalize,
              child: const Text('Change my skin profile'),
            ),
            if (widget.saved) ...[
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: busy ? null : refresh,
                child: const Text('Check again with my current profile'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _NameDialog extends StatefulWidget {
  final String current;
  const _NameDialog({required this.current});
  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final controller = TextEditingController(text: widget.current);
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  void submit() => Navigator.pop(context, controller.text.trim());

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Name this product'),
    content: TextField(
      controller: controller,
      autofocus: true,
      maxLength: 200,
      textCapitalization: TextCapitalization.words,
      onSubmitted: (_) => submit(),
      decoration: const InputDecoration(
        labelText: 'Product name',
        counterText: '',
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(widget.current.isEmpty ? 'Skip' : 'Cancel'),
      ),
      FilledButton(onPressed: submit, child: const Text('Save')),
    ],
  );
}
