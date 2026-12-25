import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import '../api.dart';
import '../app_state.dart';
import '../label_controller.dart';
import '../label_text.dart';
import '../models.dart';
import '../photo_reader.dart';
import '../theme.dart';
import '../widgets.dart';
import 'result.dart';

enum _Task { photo, research, assess }

/// Something that went wrong, in words for the user.
class _Problem implements Exception {
  final String message;
  const _Problem(this.message);
  @override
  String toString() => message;
}

/// Collects an ingredient list and has the user confirm it before it is used.
class FormulaScreen extends StatefulWidget {
  final Json? candidate;

  /// A label photo to read at once. It was taken for the list that was kept.
  final XFile? photo;
  const FormulaScreen({super.key, this.candidate, this.photo});
  @override
  State<FormulaScreen> createState() => _FormulaScreenState();
}

class _FormulaScreenState extends State<FormulaScreen> {
  /// The form as it opens for this product.
  late final Json blank = {
    'ingredientsText': widget.candidate?['ingredientsText'] ?? '',
    'category': widget.candidate?['category'] ?? 'unknown',
    'useType': widget.candidate?['useType'] ?? 'unknown',
    'fromPhoto': false,
    'photoText': null,
    'outside': <String, String>{},
  };
  final ingredients = LabelController();
  late String category;
  late String useType;
  bool confirmed = false;
  late bool fromPhoto;

  /// All the text in the photo, while the box holds only part of it.
  String? photoText;

  /// Ingredients anywhere in the photo, by ID, as they are printed.
  late Map<String, String> outside;
  ImageSource source = ImageSource.camera;
  bool useAi = false;
  _Task? task;
  Timer? waiting;
  int draftRevision = 0;

  /// What went wrong last, shown where its task was started.
  ({_Task task, Object error})? failure;
  final photoMessage = GlobalKey();

  late final AppState app = context.read<AppState>();
  String get product => widget.candidate?['id'] as String? ?? '';

  /// Whether the form opened with a list that was not checked last time.
  bool resumed = false;

  /// The list that a photo or a button replaced last.
  Json? replaced;
  final replacedMessage = GlobalKey();

  /// The list that was checked last, which need not be kept.
  String? assessed;

  /// Which names are known, as of [resolvedRevision].
  Json? resolved;
  int resolvedRevision = -1;
  Json? identity;

  bool get busy => task != null;
  bool get empty => ingredients.text.trim().isEmpty;

  @override
  void initState() {
    super.initState();
    final kept = app.drafts[product];
    fill(kept ?? blank);
    resumed = kept != null && !empty;
    final photo = widget.photo;
    if (photo == null && !resumed) return;
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => photo == null
          ? checkNames()
          : readPhoto(() async => photo, rest: kept?['photo'] == 'rest'),
    );
  }

  @override
  void dispose() {
    waiting?.cancel();
    keep();
    ingredients.dispose();
    super.dispose();
  }

  Json contents() => {
    'ingredientsText': ingredients.text,
    'category': category,
    'useType': useType,
    'fromPhoto': fromPhoto,
    'photoText': photoText,
    'outside': outside,
  };

  void fill(Json contents) {
    ingredients.text = contents['ingredientsText'] as String;
    category = contents['category'] as String;
    useType = contents['useType'] as String;
    fromPhoto = contents['fromPhoto'] as bool;
    photoText = contents['photoText'] as String?;
    outside = Map.from(contents['outside'] as Map);
  }

  /// Keeps a list that was not checked yet, so that leaving the page does not
  /// lose it. Android can also close the app while the camera is open; [photo]
  /// says what the photo is of then.
  void keep({String? photo}) {
    final text = ingredients.text.trim();
    final kept =
        photo != null ||
        !['', blank['ingredientsText'].trim(), assessed].contains(text);
    app.keepDraft(
      product,
      kept
          ? {...contents(), 'candidate': widget.candidate, 'photo': ?photo}
          : null,
    );
  }

  /// Fills the form with [next] and offers the list that it held before.
  Future<void> replaceForm(Json next) {
    replaced = contents();
    resumed = false;
    show(replacedMessage);
    return changeForm(next);
  }

  /// Fills the form with [next] and checks its names.
  Future<void> changeForm(Json next) {
    fill(next);
    return replaceLabel(ingredients.text);
  }

  /// Brings a message into view, as its button can be further down the page.
  void show(GlobalKey message) => WidgetsBinding.instance.addPostFrameCallback(
    (_) => message.currentContext?.findRenderObject()?.showOnScreen(),
  );

  Json draft() => {
    'formulaId': widget.candidate?['id'],
    'labelName': widget.candidate?['name'] as String? ?? '',
    'ingredientsText': ingredients.text.trim(),
    'category': category,
    'useType': useType,
    'confirmed': confirmed,
    'market': 'US',
  };

  /// Any change to the draft discards its confirmation and earlier answers.
  void invalidateDraft() {
    confirmed = false;
    identity = null;
    failure = null;
    draftRevision++;
  }

  /// Checks the names once the user pauses.
  void onEdited(String _) {
    setState(invalidateDraft);
    waiting?.cancel();
    waiting = Timer(const Duration(milliseconds: 700), checkNames);
  }

  /// Puts [label] in the box and checks its names.
  Future<void> replaceLabel(String label) {
    waiting?.cancel();
    setState(() {
      ingredients.text = label;
      invalidateDraft();
    });
    return checkNames();
  }

  /// Runs one task at a time and shows what goes wrong.
  Future<void> run(_Task next, Future<void> Function() action) async {
    setState(() {
      task = next;
      failure = null;
    });
    try {
      await action();
    } catch (error) {
      if (mounted) setState(() => failure = (task: next, error: error));
    } finally {
      if (mounted) setState(() => task = null);
    }
    if (failure?.task == _Task.photo) show(photoMessage);
  }

  /// Whether the phone keeps Rebound from the camera or the photos.
  static bool _isBlocked(Object error) =>
      error is PlatformException && error.code.contains('_access_');

  /// What to say about the last [of] these tasks, if it failed.
  String? problem(_Task of) => switch (failure) {
    (:final task, :final error) when task == of => switch (error) {
      PlatformException(:final code) when _isBlocked(error) =>
        'Rebound isn\'t allowed to use your ${code.startsWith('photo') ? 'photos' : 'camera'}. Allow it in Settings, or type the ingredients.',
      _Problem() || ApiFailure() => '$error',
      _ when of == _Task.photo =>
        'We couldn\'t read that photo. Try again, or type the ingredients.',
      _ => 'Something went wrong. Try again.',
    },
    _ => null,
  };

  Future<void> takePhoto(ImageSource from, {bool rest = false}) {
    source = from;
    return readPhoto(() => pickPhoto(from), rest: rest);
  }

  /// Reads a photo of the list, or of the [rest] of a list that is in the box.
  Future<void> readPhoto(
    Future<XFile?> Function() pick, {
    bool rest = false,
  }) => run(_Task.photo, () async {
    keep(photo: rest ? 'rest' : 'list');
    final XFile? image;
    try {
      image = await pick();
    } finally {
      if (mounted) keep();
    }
    if (image == null) return;
    final read = await readPhotoText(image);
    if (!mounted) return;
    if (read.all.isEmpty) {
      throw const _Problem(
        'We couldn\'t find any text in that photo. Try again closer, in good light, with the label flat.',
      );
    }
    final before = ingredients.text;
    final partial = read.list != read.all;
    final next = {
      ...contents(),
      'ingredientsText': rest
          ? addNames(before, splitNames(read.list))
          : read.list,
      'fromPhoto': true,
      if (!rest) 'outside': <String, String>{},
      'photoText': !partial && (!rest || photoText == null)
          ? null
          : rest
          ? '${photoText ?? before}\n${read.all}'
          : read.all,
    };
    await Future.wait([
      rest ? changeForm(next) : replaceForm(next),
      if (partial) findOutside(read.all),
    ]);
    if (mounted) keep();
  });

  /// Finds ingredients in [all] the text of a photo, as part of a list can be
  /// printed or read apart from the rest. They are offered, never added.
  Future<void> findOutside(String all) async {
    try {
      final result = await context.read<ReboundApi>().resolve({
        ...draft(),
        'ingredientsText': all.length > 12000 ? all.substring(0, 12000) : all,
      });
      outside = {...outside, ..._known(result)};
    } on ApiFailure {
      // The whole text can still be shown and compared.
    }
  }

  /// The names in [resolved] that are recognized, by ingredient.
  static Map<String, String> _known(Json? resolved) => {
    for (final token in List<Json>.from(
      resolved?['ingredients'] as List? ?? [],
    ))
      if (token['ingredientId'] case final String id)
        id: (token['raw'] as String).replaceFirst(RegExp(r'\.$'), ''),
  };

  /// Finds names that are unknown or may be misspelled. It only helps to correct
  /// the label, so a failed request is not reported.
  Future<void> checkNames() async {
    waiting?.cancel();
    keep();
    final revision = draftRevision;
    if (empty) {
      setState(() => resolved = null);
      return;
    }
    Json? result;
    try {
      result = await context.read<ReboundApi>().resolve(draft());
    } on ApiFailure {
      result = null;
    }
    if (!mounted || revision != draftRevision) return;
    setState(() {
      resolved = result;
      resolvedRevision = revision;
      ingredients.unknown = List<String>.from(
        result?['unresolved'] as List? ?? [],
      );
    });
  }

  /// Has AI look for the names that the dictionary does not know.
  Future<void> researchNames() => run(_Task.research, () async {
    final revision = draftRevision;
    final found = await context.read<ReboundApi>().identify(draft());
    if (found['status'] == 'unavailable') {
      throw const _Problem(
        'We couldn\'t look that up. Try again, or continue without it.',
      );
    }
    if (mounted && revision == draftRevision) setState(() => identity = found);
  });

  Future<void> assess() => run(_Task.assess, () async {
    final submitted = draft();
    final profile = context.read<AppState>().profile;
    final result = await context.read<ReboundApi>().assess(submitted, profile);
    if (!mounted) return;
    assessed = submitted['ingredientsText'] as String;
    keep();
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

  /// Replaces only the suggested entries, even if their text occurs elsewhere.
  Future<void> applySuggestions(List<Json> suggestions) {
    final names = {
      for (final suggestion in suggestions)
        suggestion['tokenIndex'] as int: suggestion['proposedName'] as String,
    };
    final label = StringBuffer();
    final text = ingredients.text;
    var copied = 0;
    var offset = 0;
    final tokens = List<Json>.from(resolved?['ingredients'] as List? ?? []);
    for (final (index, token) in tokens.indexed) {
      final entry = entryPattern(token['raw'] as String);
      final found = entry.allMatches(text, offset).firstOrNull;
      if (found == null) continue;
      offset = found.end;
      if (names[index] case final name?) {
        label
          ..write(text.substring(copied, found.start))
          ..write(name);
        copied = offset;
      }
    }
    label.write(text.substring(copied));
    return replaceLabel('$label');
  }

  @override
  Widget build(BuildContext context) {
    final candidate = widget.candidate;
    final known = _known(resolved);
    final total = (resolved?['ingredients'] as List? ?? []).length;
    final missing = [
      if (resolvedRevision == draftRevision && resolved != null)
        for (final MapEntry(key: id, value: name) in outside.entries)
          if (!known.containsKey(id)) name,
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('Check a product')),
      body: SafeArea(
        // Unlike a ListView, this has all of the form, and so its messages.
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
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
                      onPressed: busy
                          ? null
                          : () => takePhoto(ImageSource.camera),
                      icon: const Icon(Icons.photo_camera_outlined),
                      label: const Text('Take photo'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: busy
                          ? null
                          : () => takePhoto(ImageSource.gallery),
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
              if (problem(_Task.photo) case final problem?)
                Column(
                  key: photoMessage,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ErrorText(problem),
                    if (_isBlocked(failure!.error)) const SettingsButton(),
                    const SizedBox(height: 16),
                  ],
                ),
              if (replaced case final earlier?
                  when earlier['ingredientsText'].trim() != '')
                _Notice(
                  'This replaced the list you had.',
                  key: replacedMessage,
                  action: 'Bring it back',
                  onPressed: busy ? null : () => replaceForm(earlier),
                )
              else if (resumed)
                _Notice(
                  'This is the list you were working on.',
                  action: 'Start over',
                  onPressed: busy ? null : () => replaceForm(blank),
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
                  helperMaxLines: 8,
                  helperText: fromPhoto
                      ? 'Cameras misread small print. Compare this with your package, add what is missing and remove anything that isn\'t an ingredient.'
                      : null,
                ),
                onChanged: onEdited,
              ),
              if (fromPhoto)
                Wrap(
                  spacing: 8,
                  children: [
                    TextButton.icon(
                      onPressed: busy
                          ? null
                          : () => takePhoto(source, rest: true),
                      icon: const Icon(Icons.add_a_photo_outlined),
                      label: const Text('Add a photo of the rest'),
                    ),
                    if (photoText case final all?)
                      TextButton.icon(
                        onPressed: busy
                            ? null
                            : () => replaceForm({
                                ...contents(),
                                'ingredientsText': all,
                                'photoText': null,
                              }),
                        icon: const Icon(Icons.notes),
                        label: const Text('Show all the text'),
                      ),
                  ],
                ),
              const SizedBox(height: 8),
              if (resolved case final resolved?)
                _NamesCard(
                  resolved: resolved,
                  identity: identity,
                  current: resolvedRevision == draftRevision && !busy,
                  researching: task == _Task.research,
                  problem: problem(_Task.research),
                  onAccept: applySuggestions,
                  onResearch: useAi ? researchNames : null,
                  unclearPhoto: fromPhoto && known.length < total / 2,
                ),
              if (missing.isNotEmpty) ...[
                const SizedBox(height: 12),
                SectionCard(
                  children: [
                    Text(
                      'Also in your photo',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '${missing.join(', ')} ${missing.length == 1 ? 'is' : 'are'} printed apart from the list we found. Check your package before you add ${missing.length == 1 ? 'it' : 'them'}.',
                    ),
                    const SizedBox(height: 14),
                    OutlinedButton(
                      onPressed: busy
                          ? null
                          : () => replaceLabel(
                              addNames(ingredients.text, missing),
                            ),
                      child: Text('Add ${missing.length == 1 ? 'it' : 'them'}'),
                    ),
                  ],
                ),
              ],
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
              if (problem(_Task.assess) case final problem?) ErrorText(problem),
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
      ),
    );
  }
}

/// Says what happened to the list in the box, with a way to undo it.
class _Notice extends StatelessWidget {
  final String text;
  final String action;
  final VoidCallback? onPressed;
  const _Notice(
    this.text, {
    super.key,
    required this.action,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      children: [
        Semantics(liveRegion: true, child: Text(text)),
        TextButton(onPressed: onPressed, child: Text(action)),
      ],
    ),
  );
}

/// Which names were recognized, and corrections the user may accept.
class _NamesCard extends StatelessWidget {
  final Json resolved;
  final Json? identity;

  /// Whether this is about the text that is in the box now.
  final bool current;
  final bool researching;

  /// What went wrong when AI was asked for the names.
  final String? problem;
  final ValueChanged<List<Json>> onAccept;
  final VoidCallback? onResearch;

  /// Whether the names come from a photo that was mostly unreadable.
  final bool unclearPhoto;
  const _NamesCard({
    required this.resolved,
    required this.identity,
    required this.current,
    required this.researching,
    required this.problem,
    required this.onAccept,
    required this.onResearch,
    required this.unclearPhoto,
  });

  @override
  Widget build(BuildContext context) {
    final tones = ReboundTones.of(context);
    final textTheme = Theme.of(context).textTheme;
    final total = (resolved['ingredients'] as List).length;
    final unresolved = List<String>.from(resolved['unresolved'] as List);
    final near = List<Json>.from(resolved['suggestions'] as List? ?? []);
    final offered = {for (final suggestion in near) suggestion['tokenIndex']};
    final researched = [
      for (final suggestion in List<Json>.from(
        identity?['suggestions'] as List? ?? [],
      ))
        if (offered.add(suggestion['tokenIndex'])) suggestion,
    ];
    final explained = {
      for (final suggestion in [...near, ...researched]) suggestion['raw'],
    };
    final unknown = [
      for (final name in unresolved)
        if (!explained.contains(name)) name,
    ];
    final sources = List<Json>.from(identity?['sources'] as List? ?? []);
    final known = unresolved.isEmpty;
    return SectionCard(
      children: [
        Row(
          children: [
            Icon(
              known ? Icons.check_circle_outline : Icons.help_outline,
              color: known ? tones.clear.text : tones.check.text,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Semantics(
                liveRegion: true,
                child: Text(
                  known
                      ? 'We recognize every name.'
                      : 'We recognize ${total - unresolved.length} of ${count(total, 'name')}.',
                  style: textTheme.titleMedium,
                ),
              ),
            ),
          ],
        ),
        if (unclearPhoto) ...[
          const SizedBox(height: 12),
          const Text(
            'Much of this photo was hard to read. One taken closer, in good light and with the label flat, works better.',
          ),
        ],
        if (explained.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            explained.length == 1
                ? 'Did you mean this?'
                : 'Did you mean these?',
          ),
        ],
        for (final suggestion in [...near, ...researched])
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        suggestion['proposedName'] as String,
                        style: textTheme.titleMedium,
                      ),
                      Hint('Your list says “${suggestion['raw']}”.'),
                      SourcesButton(
                        ids: List<String>.from(
                          suggestion['sourceIds'] as List? ?? [],
                        ),
                        sources: sources,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                OutlinedButton(
                  onPressed: current ? () => onAccept([suggestion]) : null,
                  child: Text(
                    'Use',
                    semanticsLabel: 'Use ${suggestion['proposedName']}',
                  ),
                ),
              ],
            ),
          ),
        if (near.length + researched.length > 1) ...[
          const SizedBox(height: 14),
          OutlinedButton(
            onPressed: current
                ? () => onAccept([...near, ...researched])
                : null,
            child: Text(
              near.length + researched.length == 2
                  ? 'Use both'
                  : 'Use all ${near.length + researched.length}',
            ),
          ),
        ],
        if (unknown.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            '${identity == null ? 'We don\'t know' : 'AI found no match for'} ${unknown.join(', ')}. Check the spelling, or continue and check ${unknown.length == 1 ? 'it' : 'them'} yourself.',
          ),
          if (onResearch != null && identity == null) ...[
            if (problem case final problem?)
              ErrorText(problem)
            else
              const SizedBox(height: 10),
            if (researching)
              const Working('Looking for the names…')
            else
              OutlinedButton.icon(
                onPressed: current ? onResearch : null,
                icon: const Icon(Icons.auto_awesome_outlined),
                label: Text(
                  'Look ${unknown.length == 1 ? 'it' : 'them'} up with AI',
                ),
              ),
          ],
        ],
      ],
    );
  }
}
