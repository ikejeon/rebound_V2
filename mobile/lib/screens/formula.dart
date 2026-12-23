import 'dart:io';
import 'package:flutter/material.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' show basename, join;
import 'package:provider/provider.dart';
import '../api.dart';
import '../app_state.dart';
import '../label_text.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets.dart';
import 'result.dart';

enum _Task { photo, names, assess }

/// Collects an ingredient list and has the user confirm it before it is used.
class FormulaScreen extends StatefulWidget {
  final Json? candidate;
  const FormulaScreen({super.key, this.candidate});
  @override
  State<FormulaScreen> createState() => _FormulaScreenState();
}

class _FormulaScreenState extends State<FormulaScreen> {
  late final ingredients = TextEditingController(
    text: widget.candidate?['ingredientsText'] as String? ?? '',
  );
  late String category = widget.candidate?['category'] as String? ?? 'unknown';
  late String useType = widget.candidate?['useType'] as String? ?? 'unknown';
  bool confirmed = false;
  bool fromPhoto = false;
  bool useAi = false;
  _Task? task;
  int draftRevision = 0;
  String? error;
  Json? resolved;
  Json? identity;

  bool get busy => task != null;
  bool get empty => ingredients.text.trim().isEmpty;

  @override
  void dispose() {
    ingredients.dispose();
    super.dispose();
  }

  Json draft() => {
    'formulaId': widget.candidate?['id'],
    'labelName': widget.candidate?['name'] as String? ?? '',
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

  /// Runs one task at a time and shows [failure], or the error itself.
  Future<void> run(
    _Task next,
    Future<void> Function() action, {
    String? failure,
  }) async {
    setState(() {
      task = next;
      error = null;
    });
    try {
      await action();
    } catch (e) {
      if (mounted) setState(() => error = failure ?? '$e');
    } finally {
      if (mounted) setState(() => task = null);
    }
  }

  Future<void> photo(ImageSource source) => run(
    _Task.photo,
    failure:
        'We couldn\'t read that photo. Check that Rebound may use the camera and photos, or type the ingredients.',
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
          if (label.trim().isEmpty) {
            error =
                'We couldn\'t find any text in that photo. Try again closer, in good light, with the label flat.';
            return;
          }
          ingredients.text = label;
          fromPhoto = true;
          invalidateDraft();
        });
      } finally {
        await recognizer.close();
        _discard(image);
      }
    },
  );

  /// The picker hands over a copy, which is not needed once it has been read.
  ///
  /// On Android it also leaves a full-size copy of a library photo, under the
  /// same name in a folder beside the resized `scaled_` one.
  static void _discard(XFile copy) {
    try {
      final resized = File(copy.path);
      final name = basename(copy.path);
      if (name.startsWith('scaled_')) {
        final original = name.substring('scaled_'.length);
        for (final folder in resized.parent.listSync().whereType<Directory>()) {
          final file = File(join(folder.path, original));
          if (file.existsSync()) file.deleteSync();
        }
      }
      resized.deleteSync();
    } on FileSystemException {
      // The system clears the app's temporary files in time.
    }
  }

  Future<void> checkNames() => run(_Task.names, () async {
    final requestRevision = draftRevision;
    bool current() => mounted && requestRevision == draftRevision;
    final api = context.read<ReboundApi>();
    final result = await api.resolve(draft());
    if (!current()) return;
    setState(() => resolved = result);
    if (!useAi || (result['unresolved'] as List).isEmpty) return;
    final suggestions = await api.identify(draft());
    if (current()) setState(() => identity = suggestions);
  });

  Future<void> assess() => run(_Task.assess, () async {
    final submitted = draft();
    final profile = context.read<AppState>().profile;
    final result = await context.read<ReboundApi>().assess(submitted, profile);
    if (!mounted) return;
    setState(() => task = null);
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => ResultScreen(
          result: result,
          draft: submitted,
          requestProfile: profile,
          requestAi: useAi,
        ),
      ),
    );
  });

  /// Replaces only the suggested entry, even if its text occurs elsewhere.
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
  Widget build(BuildContext context) {
    final candidate = widget.candidate;
    return Scaffold(
      appBar: AppBar(title: const Text('Check a product')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          children: [
            Text(
              candidate?['name'] as String? ?? 'Add the ingredient list',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 8),
            Text(
              candidate == null
                  ? 'Photograph the list on the package, or paste it. You can fix anything the camera misreads.'
                  : 'Recipes change, so compare this list with the one on your package.',
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: busy ? null : () => photo(ImageSource.camera),
                    icon: const Icon(Icons.photo_camera_outlined),
                    label: const Text('Take photo'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: busy ? null : () => photo(ImageSource.gallery),
                    icon: const Icon(Icons.photo_library_outlined),
                    label: const Text('My photos'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (task == _Task.photo)
              const Padding(
                padding: EdgeInsets.only(bottom: 16),
                child: Working('Reading the photo…'),
              ),
            TextField(
              key: const Key('ingredient-input'),
              enabled: !busy,
              controller: ingredients,
              minLines: 5,
              maxLines: 12,
              maxLength: 12000,
              inputFormatters: const [PastedLabelFormatter()],
              decoration: InputDecoration(
                labelText: 'Ingredients',
                hintText: 'Water, Glycerin, Niacinamide…',
                alignLabelWithHint: true,
                counterText: '',
                helperMaxLines: 3,
                helperText: fromPhoto
                    ? 'Cameras misread small print. Compare this with your package and remove anything that isn\'t an ingredient.'
                    : null,
              ),
              onChanged: (_) => setState(invalidateDraft),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: busy || empty ? null : checkNames,
                icon: const Icon(Icons.spellcheck),
                label: const Text('Check the spelling'),
              ),
            ),
            if (task == _Task.names)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Working('Checking the names…'),
              ),
            if (resolved case final resolved?)
              _NamesCard(
                unresolved: List<String>.from(resolved['unresolved'] as List),
                identity: identity,
                onAccept: applySuggestion,
              ),
            const Heading(
              'About the product',
              hint: 'Optional. It makes explanations more useful.',
            ),
            LabelDropdown(
              label: 'Kind of product',
              options: categoryLabels,
              value: category,
              onChanged: busy
                  ? null
                  : (value) => setState(() {
                      category = value;
                      invalidateDraft();
                    }),
            ),
            const SizedBox(height: 12),
            LabelDropdown(
              label: 'How it is used',
              options: useTypeLabels,
              value: useType,
              onChanged: busy
                  ? null
                  : (value) => setState(() {
                      useType = value;
                      invalidateDraft();
                    }),
            ),
            const SizedBox(height: 20),
            Card(
              child: SwitchListTile(
                contentPadding: const EdgeInsets.fromLTRB(18, 8, 12, 12),
                value: useAi,
                onChanged: busy
                    ? null
                    : (value) => setState(() {
                        useAi = value;
                        identity = null;
                      }),
                title: const Text('Explain the ingredients with AI'),
                subtitle: const Text(aiDisclosure),
              ),
            ),
            CheckboxListTile(
              key: const Key('confirm-label'),
              contentPadding: EdgeInsets.zero,
              value: confirmed,
              onChanged: busy || empty
                  ? null
                  : (value) => setState(() => confirmed = value ?? false),
              title: const Text(
                'This list matches the one on my package, from the first ingredient to the last.',
              ),
              controlAffinity: ListTileControlAffinity.leading,
            ),
            if (error case final error?) ErrorText(error),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: busy || !confirmed || empty ? null : assess,
              child: task == _Task.assess
                  ? const Working('Checking…')
                  : const Text('See my result'),
            ),
            if (!busy && !confirmed)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Hint(
                  empty
                      ? 'Add the ingredients to continue.'
                      : 'Tick the box once you have compared the list.',
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Which names were recognized, and corrections the user may accept.
class _NamesCard extends StatelessWidget {
  final List<String> unresolved;
  final Json? identity;
  final ValueChanged<Json> onAccept;
  const _NamesCard({
    required this.unresolved,
    required this.identity,
    required this.onAccept,
  });

  @override
  Widget build(BuildContext context) {
    final tones = ReboundTones.of(context);
    final known = unresolved.isEmpty;
    final suggestions = List<Json>.from(
      identity?['suggestions'] as List? ?? [],
    );
    final sources = List<Json>.from(identity?['sources'] as List? ?? []);
    return SectionCard(
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              known ? Icons.check_circle_outline : Icons.help_outline,
              color: known ? tones.clear.text : tones.check.text,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                known
                    ? 'We recognize every name.'
                    : 'We don\'t recognize ${unresolved.join(', ')}. Check the spelling, or continue and we\'ll leave ${unresolved.length == 1 ? 'it' : 'them'} out.',
              ),
            ),
          ],
        ),
        for (final suggestion in suggestions) ...[
          const Divider(height: 32),
          Text(
            'Did you mean “${suggestion['proposedName']}”?',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 4),
          Hint('Your list says “${suggestion['raw']}”.'),
          SourcesButton(
            ids: List<String>.from(suggestion['sourceIds'] as List),
            sources: sources,
          ),
          const SizedBox(height: 4),
          OutlinedButton(
            onPressed: () => onAccept(suggestion),
            child: const Text('Use this name'),
          ),
        ],
      ],
    );
  }
}
