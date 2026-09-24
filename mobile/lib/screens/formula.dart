import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';
import '../api.dart';
import '../app_state.dart';
import '../models.dart';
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
  Future<void> photo(ImageSource source) async {
    setState(() {
      busy = true;
      error = null;
    });
    TextRecognizer? recognizer;
    try {
      final image = await ImagePicker().pickImage(
        source: source,
        maxWidth: 2400,
        imageQuality: 95,
      );
      if (image == null) return;
      recognizer = TextRecognizer(script: TextRecognitionScript.latin);
      final text = await recognizer.processImage(
        InputImage.fromFilePath(image.path),
      );
      if (!mounted) return;
      setState(() {
        ingredients.text = text.text;
        confirmed = false;
        resolved = null;
        identity = null;
        draftRevision++;
        if (text.text.trim().isEmpty) {
          error =
              'No readable text found. Try a clearer photo or enter the label manually.';
        }
      });
    } catch (_) {
      if (mounted) {
        setState(
          () => error =
              'Could not read the photo. Check camera/photo permissions, try again, or enter the ingredients.',
        );
      }
    } finally {
      await recognizer?.close();
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> identify() async {
    final requestRevision = draftRevision;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final result = await context.read<ReboundApi>().resolve(draft());
      if (mounted && requestRevision == draftRevision) {
        setState(() => resolved = result);
      }
      if (useAi && mounted && requestRevision == draftRevision) {
        final suggestions = await context.read<ReboundApi>().identify(draft());
        if (mounted && requestRevision == draftRevision) {
          setState(() => identity = suggestions);
        }
      }
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> assess() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final submitted = draft();
      final profile = context.read<AppState>().profile;
      final result = await context.read<ReboundApi>().assess(
        submitted,
        profile,
      );
      if (mounted) {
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
      }
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => busy = false);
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
    setState(() {
      confirmed = false;
      resolved = null;
      identity = null;
      draftRevision++;
    });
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
            onChanged: (_) => setState(() {
              confirmed = false;
              resolved = null;
              identity = null;
              draftRevision++;
            }),
          ),
          DropdownButtonFormField<String>(
            initialValue: category,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Product category'),
            items: categoryLabels.entries
                .map(
                  (e) => DropdownMenuItem(value: e.key, child: Text(e.value)),
                )
                .toList(),
            onChanged: busy
                ? null
                : (value) => setState(() {
                    category = value!;
                    confirmed = false;
                    resolved = null;
                    identity = null;
                    draftRevision++;
                  }),
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            initialValue: useType,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'How is it used?'),
            items: const [
              DropdownMenuItem(
                value: 'unknown',
                child: Text('Choose how it is used'),
              ),
              DropdownMenuItem(
                value: 'leave_on',
                child: Text('Leave on the skin'),
              ),
              DropdownMenuItem(value: 'rinse_off', child: Text('Rinse off')),
            ],
            onChanged: busy
                ? null
                : (value) => setState(() {
                    useType = value!;
                    confirmed = false;
                    resolved = null;
                    identity = null;
                    draftRevision++;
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
          if (identity != null && (identity!['suggestions'] as List).isNotEmpty)
            ...List<Json>.from(identity!['suggestions'] as List).map((
              suggestion,
            ) {
              final ids = List<String>.from(suggestion['sourceIds'] as List);
              final sources = List<Json>.from(identity!['sources'] as List);
              final source = sources
                  .where((s) => ids.contains(s['id']))
                  .firstOrNull;
              return Card(
                child: ListTile(
                  title: Text(
                    'Could “${suggestion['raw']}” mean “${suggestion['proposedName']}”?',
                  ),
                  subtitle: Text(
                    source?['title'] as String? ??
                        'Check the label before accepting.',
                  ),
                  isThreeLine: true,
                  onTap: () => applySuggestion(suggestion),
                  trailing: const Icon(Icons.edit_outlined),
                ),
              );
            }),
          if (identity != null && (identity!['suggestions'] as List).isNotEmpty)
            TextButton(
              onPressed: () async {
                final sources = List<Json>.from(identity!['sources'] as List);
                if (sources.isEmpty) return;
                final uri = Uri.tryParse(sources.first['url'] as String);
                if (uri != null) {
                  await launchUrl(uri, mode: LaunchMode.externalApplication);
                }
              },
              child: const Text('Review suggested source'),
            ),
          CheckboxListTile(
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
          if (error != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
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
