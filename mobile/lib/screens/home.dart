import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import '../api.dart';
import '../app_state.dart';
import '../beta_key.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets.dart';
import 'about.dart';
import 'capture.dart';
import 'formula.dart';
import 'lookup.dart';
import 'profile.dart';
import 'saved.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int index = 0;
  final skin = GlobalKey<ProfileScreenState>();

  @override
  void initState() {
    super.initState();
    if (defaultTargetPlatform == TargetPlatform.android) resumePhoto();
  }

  /// Android can close the app while the camera is open, and then hands over the
  /// photo when the app starts again.
  Future<void> resumePhoto() async {
    final XFile? photo;
    try {
      photo = (await ImagePicker().retrieveLostData()).file;
    } on Exception {
      return; // The user can take the photo again.
    }
    if (photo == null || !mounted) return;
    final draft = context
        .read<AppState>()
        .drafts
        .values
        .where((draft) => draft['photo'] != null)
        .lastOrNull;
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => FormulaScreen(
          candidate: draft?['candidate'] as Json?,
          photo: photo,
        ),
      ),
    );
  }

  Future<void> open(int tab) async {
    if (tab != index && !await skin.currentState!.finish()) return;
    if (mounted) setState(() => index = tab);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const _Wordmark(),
      actions: [
        IconButton(
          tooltip: 'How Rebound works',
          icon: const Icon(Icons.info_outline),
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute<void>(builder: (_) => const AboutScreen()),
          ),
        ),
        const SizedBox(width: 8),
      ],
    ),
    body: SafeArea(
      child: IndexedStack(
        index: index,
        children: [
          ScanHome(onEditAvoided: () => open(2)),
          const SavedScreen(),
          ProfileScreen(key: skin, embedded: true),
        ],
      ),
    ),
    bottomNavigationBar: NavigationBar(
      selectedIndex: index,
      onDestinationSelected: open,
      destinations: const [
        NavigationDestination(
          icon: Icon(Icons.document_scanner_outlined),
          selectedIcon: Icon(Icons.document_scanner),
          label: 'Check',
        ),
        NavigationDestination(
          icon: Icon(Icons.bookmark_border),
          selectedIcon: Icon(Icons.bookmark),
          label: 'Saved',
        ),
        NavigationDestination(
          icon: Icon(Icons.person_outline),
          selectedIcon: Icon(Icons.person),
          label: 'Your skin',
        ),
      ],
    ),
  );
}

class _Wordmark extends StatelessWidget {
  const _Wordmark();
  @override
  Widget build(BuildContext context) {
    final tone = ReboundTones.of(context).neutral;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Flexible(
          child: Text(
            'rebound',
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w800,
              letterSpacing: -1,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: tone.surface,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            'Beta',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: tone.text,
            ),
          ),
        ),
      ],
    );
  }
}

class ScanHome extends StatefulWidget {
  final VoidCallback onEditAvoided;
  const ScanHome({super.key, required this.onEditAvoided});
  @override
  State<ScanHome> createState() => _ScanHomeState();
}

class _ScanHomeState extends State<ScanHome> {
  Future<List<Json>>? catalog;

  // A block body: setState rejects a callback that returns the Future.
  void showCatalog(Future<List<Json>> loading) => setState(() {
    catalog = loading;
  });

  /// Tries [key] and keeps it if the service accepts it; else says why not.
  Future<String?> tryKey(String key) async {
    if (!BetaKey.isWellFormed(key)) {
      return 'That doesn\'t look like an invitation key. Copy all of it.';
    }
    final api = context.read<ReboundApi>();
    final old = api.betaToken;
    api.betaToken = key;
    try {
      final loaded = await api.catalog();
      await BetaKey.write(key);
      if (mounted) showCatalog(Future.value(loaded));
      return null;
    } catch (e) {
      api.betaToken = old;
      return e is ApiFailure && e.unauthorized
          ? 'This invitation key isn\'t active. Check it, or ask for a new one.'
          : '$e';
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    catalog ??= context.read<ReboundApi>().catalog();
  }

  void edit([Json? product]) => Navigator.push(
    context,
    MaterialPageRoute<void>(builder: (_) => FormulaScreen(candidate: product)),
  );

  Future<void> barcode() async {
    final code = await Navigator.push<String>(
      context,
      MaterialPageRoute(builder: (_) => const BarcodeScreen()),
    );
    if (code == null || !mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => LookupScreen(barcode: code)),
    );
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: context.read<ReboundApi>().keyRefused,
    builder: (context, needsKey, _) => shelf(needsKey),
  );

  Widget shelf(bool needsKey) => FutureBuilder<List<Json>>(
    future: catalog,
    builder: (context, snapshot) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
        children: [
          Text(
            'Know what\'s in your skincare.',
            style: Theme.of(context).textTheme.headlineLarge,
          ),
          const SizedBox(height: 12),
          Text(
            'Photograph an ingredient list. Rebound looks for what you avoid and explains the rest in plain words.',
            style: Theme.of(context).textTheme.bodyLarge,
          ),
          const SizedBox(height: 24),
          if (needsKey)
            SectionCard(
              children: [
                Text(
                  'Welcome to the beta',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 6),
                const Text(
                  'Rebound is open to invited testers for now. Enter the key from your invitation to start.',
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => InvitationDialog(tryKey: tryKey),
                  ),
                  child: const Text('Enter invitation key'),
                ),
              ],
            )
          else ...[
            FilledButton.icon(
              onPressed: edit,
              icon: const Icon(Icons.photo_camera_outlined),
              label: const Text('Check an ingredient list'),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: barcode,
              icon: const Icon(Icons.qr_code_scanner),
              label: const Text('Scan a barcode'),
            ),
            const SizedBox(height: 16),
            _AvoidedCard(onEdit: widget.onEditAvoided),
            const Heading(
              'Try an example',
              hint: 'These lists were checked against the maker\'s website.',
            ),
            if (snapshot.hasError)
              RetryCard(
                error: snapshot.error,
                onRetry: () =>
                    showCatalog(context.read<ReboundApi>().catalog()),
              )
            else if (!snapshot.hasData)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              )
            else
              for (final product in snapshot.data!)
                ProductCard(product: product, onTap: () => edit(product)),
          ],
          const SizedBox(height: 16),
          const _PrivacyNote(),
        ],
      );
    },
  );
}

/// Shows what labels are checked for, which is what makes a result useful.
class _AvoidedCard extends StatelessWidget {
  final VoidCallback onEdit;
  const _AvoidedCard({required this.onEdit});
  @override
  Widget build(BuildContext context) {
    final avoided = context.watch<AppState>().profile.avoidIngredients;
    final textTheme = Theme.of(context).textTheme;
    return Card(
      margin: EdgeInsets.zero,
      child: ListTile(
        contentPadding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        leading: VerdictBadge(avoided.isEmpty ? Verdict.noList : Verdict.avoid),
        title: Text(avoided.isEmpty ? 'What do you avoid?' : 'Looking out for'),
        titleTextStyle: textTheme.titleMedium,
        subtitle: Text(
          avoided.isEmpty
              ? 'Add fragrance, parabens or anything else, and every label is checked for it.'
              : avoided.join(', '),
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: onEdit,
      ),
    );
  }
}

class _PrivacyNote extends StatelessWidget {
  const _PrivacyNote();
  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Icon(
        Icons.lock_outline,
        size: 18,
        color: ReboundTones.of(context).mutedText,
      ),
      const SizedBox(width: 10),
      const Expanded(
        child: Hint(
          'Photos are read on this phone, unless you turn on reading them with AI. Your skin profile is saved here, and sent when Rebound checks or explains a label.',
        ),
      ),
    ],
  );
}

/// Asks for an invitation key and stays open until one works.
class InvitationDialog extends StatefulWidget {
  final Future<String?> Function(String key) tryKey;
  const InvitationDialog({super.key, required this.tryKey});
  @override
  State<InvitationDialog> createState() => _InvitationDialogState();
}

class _InvitationDialogState extends State<InvitationDialog> {
  final controller = TextEditingController();
  bool busy = false;
  String? problem;
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    setState(() => busy = true);
    final result = await widget.tryKey(controller.text.trim());
    if (!mounted) return;
    if (result == null) {
      Navigator.pop(context);
    } else {
      setState(() {
        busy = false;
        problem = result;
      });
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Invitation key'),
    content: TextField(
      controller: controller,
      autofocus: true,
      autocorrect: false,
      enableSuggestions: false,
      enabled: !busy,
      onSubmitted: (_) => submit(),
      decoration: InputDecoration(
        labelText: 'Paste your key',
        errorText: problem,
        errorMaxLines: 4,
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: busy ? null : submit,
        child: Text(busy ? 'Checking…' : 'Continue'),
      ),
    ],
  );
}
