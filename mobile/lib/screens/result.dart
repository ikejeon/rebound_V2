import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../api.dart';
import '../app_state.dart';
import '../models.dart';
import 'profile.dart';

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
    setState(() {
      aiBusy = true;
      aiError = null;
    });
    try {
      final explanation = await context.read<ReboundApi>().explain(
        widget.draft != null && assessmentId == widget.result.coreId
            ? widget.draft!
            : currentDraft(),
        widget.requestProfile != null && assessmentId == widget.result.coreId
            ? widget.requestProfile!
            : context.read<AppState>().profile,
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
      final details = <String, Json>{};
      for (final finding in [...result.findings, ...result.goals]) {
        for (final id in List<String>.from(finding['evidenceIds'] ?? [])) {
          if (details.containsKey(id)) continue;
          try {
            details[id] = await api.evidence(id);
          } catch (_) {
            // Preserve the result during outages. Previously fetched details remain.
            final old = (result.data['evidenceDetails'] as Map?)?[id];
            if (old is Map) details[id] = Json.from(old);
          }
        }
      }
      result.data['evidenceDetails'] = details;
      await state.save(result);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Assessment saved on this device.')),
        );
      }
    } catch (_) {
      if (mounted) {
        setState(() => error = 'Could not save this assessment. Please retry.');
      }
    }
  }

  Future<void> evidence(String id) async {
    try {
      final cached = (result.data['evidenceDetails'] as Map?)?[id];
      final data = cached is Map
          ? Json.from(cached)
          : await context.read<ReboundApi>().evidence(id);
      final details = Json.from(result.data['evidenceDetails'] as Map? ?? {});
      details[id] = data;
      result.data['evidenceDetails'] = details;
      if (!mounted) return;
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (context) => SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  data['title'],
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 12),
                Text(data['summary']),
                const SizedBox(height: 12),
                Text(
                  'Applicability: ${(data['applicability'] as Map).values.join(' · ')}',
                ),
                const SizedBox(height: 12),
                Text(
                  data['reviewedBy'] == null
                      ? 'Reference material; not a reviewed scoring rule.'
                      : 'Reviewed by ${data['reviewedBy']}',
                ),
                TextButton(
                  onPressed: () => openSource(data['url']),
                  child: const Text('Read original source'),
                ),
              ],
            ),
          ),
        ),
      );
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    }
  }

  Future<void> aiSource(Json data) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                data['title'] as String,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 10),
              Text(data['excerpt'] as String),
              const SizedBox(height: 10),
              Text(
                'Retrieved ${data['retrievedAt']} · Web source; AI explanation is not human-reviewed.',
              ),
              TextButton(
                onPressed: () => openSource(data['url'] as String?),
                child: const Text('Read original source'),
              ),
            ],
          ),
        ),
      ),
    );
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

  Future<void> openSource(String? url) async {
    final uri = Uri.tryParse(url ?? '');
    if (uri == null || !['http', 'https'].contains(uri.scheme)) return;
    try {
      if (!await launchUrl(uri, mode: LaunchMode.externalApplication) &&
          mounted) {
        setState(() => error = 'Could not open the source.');
      }
    } catch (_) {
      if (mounted) setState(() => error = 'Could not open the source.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final formula = result.formula;
    final explanation = result.explanation;
    final aiSources = List<Json>.from(explanation?['sources'] ?? []);
    return Scaffold(
      appBar: AppBar(title: const Text('Your assessment')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            if (result.brand.isNotEmpty)
              Text(
                result.brand.toUpperCase(),
                style: Theme.of(context).textTheme.labelLarge,
              ),
            const SizedBox(height: 6),
            Text(result.name, style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 20),
            Card(
              color: const Color(0xFFE8EEE5),
              child: Padding(
                padding: const EdgeInsets.all(22),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('PERSONAL SUITABILITY'),
                    const SizedBox(height: 8),
                    Text(
                      result.scoreLabel,
                      style: Theme.of(context).textTheme.headlineLarge,
                    ),
                    const SizedBox(height: 10),
                    Text(
                      result.hasConflict
                          ? 'Review the avoidance conflict below before considering any score.'
                          : result.status == 'outside_scope'
                          ? 'This product requires an assessment method outside the current scope.'
                          : result.score == null
                          ? 'We show what is known and what is missing. An unavailable score is not a judgment about this product.'
                          : 'An estimate under the reviewed model, not a guarantee of how your skin will respond.',
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            if (explanation != null && explanation['status'] != 'unavailable')
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'AI explanation',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: 8),
                      Text(explanation['summary'] as String),
                      ...List<String>.from(
                        explanation['summarySourceIds'] ?? [],
                      ).map((id) {
                        final matches = aiSources.where((s) => s['id'] == id);
                        if (matches.isEmpty) return const SizedBox.shrink();
                        return TextButton(
                          onPressed: () => aiSource(matches.first),
                          child: Text('Source: ${matches.first['title']}'),
                        );
                      }),
                      const SizedBox(height: 8),
                      const Text(
                        'Generated from sources for this label and profile. It is not a reviewed suitability score.',
                      ),
                      ...List<String>.from(explanation['conflicts'] ?? []).map(
                        (warning) => Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: Text(
                            warning,
                            style: const TextStyle(
                              color: Color(0xFF934312),
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                      ...List<Json>.from(explanation['claims'] ?? []).map(
                        (claim) => Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(claim['text'] as String),
                              ...List<String>.from(
                                claim['sourceIds'] as List,
                              ).map((id) {
                                final matches = aiSources.where(
                                  (s) => s['id'] == id,
                                );
                                if (matches.isEmpty) {
                                  return const SizedBox.shrink();
                                }
                                return TextButton(
                                  onPressed: () => aiSource(matches.first),
                                  child: Text(
                                    'Source: ${matches.first['title']}',
                                  ),
                                );
                              }),
                            ],
                          ),
                        ),
                      ),
                      if ((explanation['uncovered'] as List? ?? []).isNotEmpty)
                        Text(
                          'Limited source coverage: ${(explanation['uncovered'] as List).join(', ')}',
                        ),
                      Text(
                        'Knowledge revision: ${explanation['knowledgeRevision']}',
                      ),
                    ],
                  ),
                ),
              ),
            if (aiBusy)
              const Card(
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
                        child: Text(
                          'Researching sources and writing your explanation…',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            if (!aiBusy &&
                (explanation == null || explanation['status'] == 'unavailable'))
              OutlinedButton(
                onPressed: busy ? null : confirmAndExplain,
                child: const Text('Generate AI explanation'),
              ),
            if (aiError != null)
              Text(
                aiError!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            if (result.goals.isEmpty)
              OutlinedButton.icon(
                onPressed: busy ? null : personalize,
                icon: const Icon(Icons.person_outline),
                label: const Text('Add your skin goals'),
              ),
            const SizedBox(height: 16),
            Text(
              'Findings to review',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 12),
            ...result.findings.map(
              (finding) => Card(
                color: finding['kind'] == 'avoidance_conflict'
                    ? const Color(0xFFFFE9D9)
                    : null,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            finding['kind'] == 'avoidance_conflict'
                                ? Icons.warning_amber_rounded
                                : Icons.info_outline,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              finding['title'],
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(finding['detail']),
                      ...List<String>.from(finding['evidenceIds'] ?? []).map(
                        (id) => TextButton(
                          onPressed: () => evidence(id),
                          child: const Text('See supporting source'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (result.goals.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text('Your goals', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 12),
              ...result.goals.map(
                (goal) => Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${goalLabels[goal['goal']] ?? goal['goal']} · ${goal['score'] == null ? 'Not established' : '${goal['score']} / 100'}',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 8),
                        Text(goal['reason']),
                        ...List<String>.from(goal['evidenceIds'] ?? []).map(
                          (id) => TextButton(
                            onPressed: () => evidence(id),
                            child: const Text('See supporting source'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 16),
            Card(
              child: ExpansionTile(
                title: const Text('Ingredient declaration'),
                subtitle: Text(
                  '${formula['ingredients'].length} label entries · ${formula['unresolved'].length} unresolved',
                ),
                children: [
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: SelectableText(formula['rawText']),
                  ),
                ],
              ),
            ),
            Card(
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
                        Text(
                          'Assessment model: ${result.data['modelVersion']}',
                        ),
                        Text(
                          'Evidence version: ${result.data['evidenceVersion']}',
                        ),
                        Text('Assessed: ${result.data['assessedAt']}'),
                        if (explanation != null)
                          Text(
                            'AI model: ${explanation['model'] ?? 'unavailable'} · Prompt: ${explanation['promptVersion']}',
                          ),
                        if (formula['sourceUrl'] != null)
                          TextButton(
                            onPressed: () => openSource(formula['sourceUrl']),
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
            ),
            if (widget.saved)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  'Saved snapshot. Your current profile or the available evidence may have changed.',
                ),
              ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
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

class CompareScreen extends StatelessWidget {
  final List<AssessmentResult> results;
  const CompareScreen({super.key, required this.results});
  @override
  Widget build(BuildContext context) {
    final comparable =
        results.map((r) => r.data['profileHash']).toSet().length == 1 &&
        results.map((r) => r.data['modelVersion']).toSet().length == 1 &&
        results.map((r) => r.data['evidenceVersion']).toSet().length == 1 &&
        results
                .map((r) => r.explanation?['knowledgeRevision'])
                .toSet()
                .length ==
            1 &&
        results
                .map((r) => r.goals.map((g) => g['goal']).join(','))
                .toSet()
                .length ==
            1;
    return Scaffold(
      appBar: AppBar(title: const Text('Compare your products')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            comparable
                ? 'Same profile and assessment model. Missing scores remain unknown.'
                : 'These snapshots use different profiles, goals, or models. Reassess both before comparing numbers.',
          ),
          const SizedBox(height: 16),
          ...results.map(
            (result) => Card(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      result.name,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 12),
                    Text('Personal suitability: ${result.scoreLabel}'),
                    if (result.hasConflict)
                      const Text(
                        'Avoidance conflict present',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF934312),
                        ),
                      ),
                    ...result.goals.map(
                      (g) => Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          '${goalLabels[g['goal']]}: ${g['score'] ?? 'Not established'}',
                        ),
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
                          builder: (_) =>
                              ResultScreen(result: result, saved: true),
                        ),
                      ),
                      child: const Text('Read full assessment'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
