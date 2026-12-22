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
  bool busy = false;
  bool aiBusy = false;
  int generation = 0;
  String? error;
  String? aiError;

  @override
  void initState() {
    super.initState();
    if (widget.requestAi) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          if (widget.saved) {
            refresh(requestExplanation: true);
          } else {
            explain();
          }
        }
      });
    }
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
    final currentGeneration = ++generation;
    final assessmentId = result.coreId;
    // The submitted draft and profile apply until this result is reassessed.
    final original = assessmentId == widget.result.coreId;
    setState(() {
      aiBusy = true;
      aiError = null;
    });
    try {
      final explanation = await context.read<ReboundApi>().explain(
        (original ? widget.draft : null) ?? currentDraft(),
        (original ? widget.requestProfile : null) ??
            context.read<AppState>().profile,
      );
      if (mounted &&
          currentGeneration == generation &&
          assessmentId == result.coreId &&
          explanation['assessmentId'] == assessmentId) {
        setState(() {
          result.data['explanation'] = explanation;
          if (explanation['status'] == 'unavailable') {
            aiError = explanation['summary'] as String;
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

  Future<void> refresh({bool requestExplanation = false}) async {
    generation++;
    final previouslyExplained = result.explanation != null || widget.requestAi;
    setState(() {
      busy = true;
      aiBusy = false;
      error = null;
    });
    try {
      final updated = await context.read<ReboundApi>().assess(
        currentDraft(),
        context.read<AppState>().profile,
      );
      if (mounted) setState(() => result = updated);
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) {
        setState(() => busy = false);
        if ((previouslyExplained || requestExplanation) && error == null) {
          explain();
        }
      }
    }
  }

  Future<void> personalize() async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => const ProfileScreen()),
    );
    if (saved == true && mounted) await refresh();
  }

  Future<void> save() async {
    final state = context.read<AppState>();
    final api = context.read<ReboundApi>();
    try {
      final cached = result.evidenceDetails;
      final ids = {
        for (final item in [...result.findings, ...result.goals])
          ...List<String>.from(item['evidenceIds'] ?? []),
      };
      final details = <String, dynamic>{};
      for (final id in ids) {
        try {
          details[id] = await api.evidence(id);
        } catch (_) {
          // Preserve the result during outages. Previously fetched details remain.
          if (cached[id] is Map) details[id] = cached[id];
        }
      }
      result.data['evidenceDetails'] = details;
      await state.save(result);
      if (mounted) showMessage(context, 'Assessment saved on this device.');
    } catch (_) {
      if (mounted) {
        setState(() => error = 'Could not save this assessment. Please retry.');
      }
    }
  }

  Future<void> showEvidence(String id) async {
    try {
      final details = result.evidenceDetails;
      final data = Json.from(
        details[id] as Map? ?? await context.read<ReboundApi>().evidence(id),
      );
      result.data['evidenceDetails'] = {...details, id: data};
      if (!mounted) return;
      await showSourceSheet(
        context,
        title: data['title'] as String,
        details: [
          data['summary'] as String,
          'Applicability: ${(data['applicability'] as Map).values.join(' · ')}',
          data['reviewedBy'] == null
              ? 'Reference material; not a reviewed scoring rule.'
              : 'Reviewed by ${data['reviewedBy']}',
        ],
        onOpen: () => open(data['url'] as String?),
      );
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    }
  }

  Future<void> showAiSource(Json source) => showSourceSheet(
    context,
    title: source['title'] as String,
    details: [
      source['excerpt'] as String,
      'Retrieved ${source['retrievedAt']} · Web source; AI explanation is not human-reviewed.',
    ],
    onOpen: () => open(source['url'] as String?),
  );

  Future<void> open(String? url) async {
    if (!await openSource(url) && mounted) {
      setState(() => error = 'Could not open the source.');
    }
  }

  Future<void> confirmAndExplain() async {
    final approved = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Generate an AI explanation?'),
        content: const Text(
          'Rebound will search trusted sources using ingredient names. DeepSeek will receive this formula and your current skin profile to write a personal explanation.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Continue'),
          ),
        ],
      ),
    );
    if (approved == true && mounted) {
      if (widget.saved) {
        await refresh(requestExplanation: true);
      } else {
        explain();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final explanation = result.explanation;
    final explained =
        explanation != null && explanation['status'] != 'unavailable';
    final textTheme = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Your assessment')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            if (result.brand.isNotEmpty)
              Text(result.brand.toUpperCase(), style: textTheme.labelLarge),
            const SizedBox(height: 6),
            Text(result.name, style: textTheme.headlineSmall),
            const SizedBox(height: 20),
            SuitabilityCard(result: result),
            const SizedBox(height: 12),
            if (explained)
              ExplanationCard(
                explanation: explanation,
                onOpenSource: showAiSource,
              ),
            if (aiBusy) const ExplanationProgressCard(),
            if (!aiBusy && !explained)
              OutlinedButton(
                onPressed: busy ? null : confirmAndExplain,
                child: const Text('Generate AI explanation'),
              ),
            if (aiError != null) ErrorText(aiError!),
            if (result.goals.isEmpty)
              OutlinedButton.icon(
                onPressed: busy ? null : personalize,
                icon: const Icon(Icons.person_outline),
                label: const Text('Add your skin goals'),
              ),
            const SizedBox(height: 16),
            Text('Findings to review', style: textTheme.titleLarge),
            const SizedBox(height: 12),
            for (final finding in result.findings)
              FindingCard(finding: finding, onOpenEvidence: showEvidence),
            if (result.goals.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text('Your goals', style: textTheme.titleLarge),
              const SizedBox(height: 12),
              for (final goal in result.goals)
                GoalCard(goal: goal, onOpenEvidence: showEvidence),
            ],
            const SizedBox(height: 16),
            DeclarationCard(formula: result.formula),
            ProvenanceCard(result: result, onOpenSource: open),
            if (widget.saved)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  'Saved snapshot. Your current profile or the available evidence may have changed.',
                ),
              ),
            if (error != null) ErrorText(error!),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: busy ? null : save,
              icon: const Icon(Icons.bookmark_border),
              label: const Text('Save assessment'),
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: busy ? null : personalize,
              child: const Text('Update profile and reassess'),
            ),
            TextButton(
              onPressed: busy ? null : refresh,
              child: Text(
                busy ? 'Updating…' : 'Reassess with current evidence',
              ),
            ),
          ],
        ),
      ),
    );
  }
}
