import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image_picker/image_picker.dart';
import '../api.dart';
import '../app_state.dart';
import '../label_text.dart';
import '../models.dart';
import '../widgets.dart';
import 'result.dart';

class FormulaScreen extends StatefulWidget {
  final Json? candidate;
  const FormulaScreen({super.key, this.candidate});
  @override
  State<FormulaScreen> createState() => _FormulaScreenState();
}

class _FormulaScreenState extends State<FormulaScreen> {
  late final TextEditingController ingredients;
  late final TextEditingController labelName;
  late String category;
  late String useType;
  bool confirmed = false;
  bool useAi = false;
  bool busy = false;
  int draftRevision = 0;
  String? error;
  Json? resolved;
  Json? identity;
  @override
  void initState() {
    super.initState();
    ingredients = TextEditingController(
      text: widget.candidate?['ingredientsText'] as String? ?? '',
    );
    labelName = TextEditingController(
      text: widget.candidate?['name'] as String? ?? '',
    );
    category = widget.candidate?['category'] as String? ?? 'unknown';
    useType = widget.candidate?['useType'] as String? ?? 'unknown';
  }

  @override
  void dispose() {
    ingredients.dispose();
    labelName.dispose();
    super.dispose();
  }

  Json draft() => {
    'formulaId': widget.candidate?['id'],
    'labelName': labelName.text.trim(),
    'ingredientsText': ingredients.text.trim(),
    'category': category,
    'useType': useType,
    'confirmed': confirmed,
    'market': 'US',
  };

  /// Any change to the label discards its confirmation and earlier answers.
  void invalidateDraft() {
    confirmed = false;
    resolved = null;
    identity = null;
    draftRevision++;
  }

  /// Runs one action at a time and shows [failure], or the error itself.
  Future<void> run(Future<void> Function() action, {String? failure}) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await action();
    } catch (e) {
      if (mounted) setState(() => error = failure ?? '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> photo(ImageSource source) => run(
    failure:
        'Could not read the photo. Check camera/photo permissions, try again, or enter the ingredients.',
    () async {
      final image = await ImagePicker().pickImage(
        source: source,
        maxWidth: 2400,
        imageQuality: 95,
      );
      if (image == null) return;
      final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
      try {
        final recognized = await recognizer.processImage(
          InputImage.fromFilePath(image.path),
        );
        if (!mounted) return;
        final label = joinWrappedLines(
          recognized.blocks.map((block) => block.text),
        );
        setState(() {
          ingredients.text = label;
          invalidateDraft();
          if (label.trim().isEmpty) {
            error =
                'No readable text found. Try a clearer photo or enter the label manually.';
          }
        });
      } finally {
        await recognizer.close();
      }
    },
  );

  Future<void> identify() => run(() async {
    final requestRevision = draftRevision;
    bool current() => mounted && requestRevision == draftRevision;
    final api = context.read<ReboundApi>();
    final result = await api.resolve(draft());
    if (!current()) return;
    setState(() => resolved = result);
    if (!useAi) return;
    final suggestions = await api.identify(draft());
    if (current()) setState(() => identity = suggestions);
  });

  Future<void> assess() => run(() async {
    final submitted = draft();
    final profile = context.read<AppState>().profile;
    final result = await context.read<ReboundApi>().assess(submitted, profile);
    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ResultScreen(
          result: result,
          draft: submitted,
          requestProfile: profile,
          requestAi: useAi,
        ),
      ),
    );
  });

  Json? sourceFor(Json suggestion) {
    final cited = suggestion['sourceIds'] as List;
    return List<Json>.from(
      identity!['sources'] as List,
    ).where((source) => cited.contains(source['id'])).firstOrNull;
  }

  Future<void> reviewSource(Json source) async {
    if (!await openSource(source['url'] as String?) && mounted) {
      setState(() => error = 'Could not open the source.');
    }
  }

  void applySuggestion(Json suggestion) {
    if (resolved == null) return;
    final index = suggestion['tokenIndex'] as int;
    final tokens = List<Json>.from(resolved!['ingredients'] as List);
    if (index < 0 || index >= tokens.length) return;
    var offset = 0;
    for (var i = 0; i <= index; i++) {
      final raw = tokens[i]['raw'] as String;
      offset = ingredients.text.indexOf(raw, offset);
      if (offset < 0) return;
      if (i == index) {
        final proposed = suggestion['proposedName'] as String;
        ingredients.text = ingredients.text.replaceRange(
          offset,
          offset + raw.length,
          proposed,
        );
      } else {
        offset += raw.length;
      }
    }
    setState(invalidateDraft);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Confirm the ingredient label')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            widget.candidate?['name'] as String? ?? 'Start with the label',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 10),
          const Text(
            'Photograph the English / INCI ingredient panel, or paste its text. Remove headings and directions. Check every ingredient before continuing.',
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: busy ? null : () => photo(ImageSource.camera),
                icon: const Icon(Icons.camera_alt_outlined),
                label: const Text('Take photo'),
              ),
              OutlinedButton.icon(
                onPressed: busy ? null : () => photo(ImageSource.gallery),
                icon: const Icon(Icons.photo_outlined),
                label: const Text('Choose photo'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (widget.candidate == null) ...[
            TextField(
              controller: labelName,
              enabled: !busy,
              maxLength: 200,
              onChanged: (_) => draftRevision++,
              decoration: const InputDecoration(
                labelText: 'Product name (optional)',
                helperText: 'Give this label a name for your saved shelf.',
              ),
            ),
            const SizedBox(height: 16),
          ],
          TextField(
            key: const Key('ingredient-input'),
            enabled: !busy,
            controller: ingredients,
            minLines: 5,
            maxLines: 12,
            maxLength: 12000,
            decoration: const InputDecoration(
              labelText: 'Complete ingredient declaration',
              alignLabelWithHint: true,
            ),
            onChanged: (_) => setState(invalidateDraft),
          ),
          LabelDropdown(
            label: 'Product category',
            options: categoryLabels,
            value: category,
            onChanged: busy
                ? null
                : (value) => setState(() {
                    category = value;
                    invalidateDraft();
                  }),
          ),
          const SizedBox(height: 16),
          LabelDropdown(
            label: 'How is it used?',
            options: useTypeLabels,
            value: useType,
            onChanged: busy
                ? null
                : (value) => setState(() {
                    useType = value;
                    invalidateDraft();
                  }),
          ),
          const SizedBox(height: 16),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: useAi,
            onChanged: busy
                ? null
                : (value) => setState(() {
                    useAi = value ?? false;
                    identity = null;
                  }),
            title: const Text('Add an AI explanation'),
            subtitle: const Text(
              'Rebound sends ingredient text to trusted-source search. DeepSeek receives the ingredient information and your skin profile to write the explanation.',
            ),
            controlAffinity: ListTileControlAffinity.leading,
          ),
          OutlinedButton(
            onPressed: busy || ingredients.text.trim().isEmpty
                ? null
                : identify,
            child: const Text('Check ingredient names'),
          ),
          if (resolved != null)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  (resolved!['unresolved'] as List).isEmpty
                      ? 'All listed names were identified. Please still confirm that the full label was captured.'
                      : 'Names needing review: ${(resolved!['unresolved'] as List).join(', ')}. These will remain unknown until clarified.',
                ),
              ),
            ),
          if (identity != null)
            for (final suggestion in List<Json>.from(
              identity!['suggestions'] as List,
            ))
              SuggestionCard(
                suggestion: suggestion,
                source: sourceFor(suggestion),
                onAccept: () => applySuggestion(suggestion),
                onReview: reviewSource,
              ),
          CheckboxListTile(
            key: const Key('confirm-label'),
            contentPadding: EdgeInsets.zero,
            value: confirmed,
            onChanged: busy
                ? null
                : (value) => setState(() => confirmed = value ?? false),
            title: const Text(
              'I checked this against the complete ingredient label on my product.',
            ),
            controlAffinity: ListTileControlAffinity.leading,
          ),
          if (error != null) ErrorText(error!),
          FilledButton(
            onPressed: busy || !confirmed || ingredients.text.trim().isEmpty
                ? null
                : assess,
            child: busy
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('See assessment'),
          ),
          const SizedBox(height: 12),
          const Text(
            'Photos stay on this device. Rebound processes the confirmed text and profile for the assessment. Shared ingredient and formula research is cached; personal explanations stay on this device. DeepSeek handles personal explanation input under its own terms.',
            style: TextStyle(fontSize: 12),
          ),
        ],
      ),
    ),
  );
}

/// A proposed correction. It changes the label only when the user accepts it.
class SuggestionCard extends StatelessWidget {
  final Json suggestion;
  final Json? source;
  final VoidCallback onAccept;
  final ValueChanged<Json> onReview;
  const SuggestionCard({
    super.key,
    required this.suggestion,
    required this.source,
    required this.onAccept,
    required this.onReview,
  });
  @override
  Widget build(BuildContext context) => Card(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ListTile(
          title: Text(
            'Could “${suggestion['raw']}” mean “${suggestion['proposedName']}”?',
          ),
          subtitle: Text(
            source?['title'] as String? ?? 'Check the label before accepting.',
          ),
          isThreeLine: true,
          onTap: onAccept,
          trailing: const Icon(Icons.edit_outlined),
        ),
        if (source case final source?)
          TextButton(
            onPressed: () => onReview(source),
            child: const Text('Review suggested source'),
          ),
      ],
    ),
  );
}
