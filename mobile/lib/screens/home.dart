import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../api.dart';
import '../app_state.dart';
import '../beta_key.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets.dart';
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
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text(
        'rebound',
        style: TextStyle(fontWeight: FontWeight.w700, letterSpacing: -1),
      ),
      actions: [
        Padding(
          padding: const EdgeInsets.only(right: 16),
          child: Chip(
            label: const Text('PRIVATE PREVIEW'),
            labelStyle: Theme.of(context).textTheme.labelSmall,
            visualDensity: VisualDensity.compact,
          ),
        ),
      ],
    ),
    body: SafeArea(
      child: IndexedStack(
        index: index,
        children: [
          const ScanHome(),
          const SavedScreen(),
          ProfileScreen(
            key: ValueKey(context.watch<AppState>().profile),
            embedded: true,
          ),
        ],
      ),
    ),
    bottomNavigationBar: NavigationBar(
      selectedIndex: index,
      onDestinationSelected: (value) => setState(() => index = value),
      destinations: const [
        NavigationDestination(
          icon: Icon(Icons.document_scanner_outlined),
          label: 'Discover',
        ),
        NavigationDestination(
          icon: Icon(Icons.bookmark_border),
          label: 'Saved',
        ),
        NavigationDestination(
          icon: Icon(Icons.person_outline),
          label: 'Your skin',
        ),
      ],
    ),
  );
}

class ScanHome extends StatefulWidget {
  const ScanHome({super.key});
  @override
  State<ScanHome> createState() => _ScanHomeState();
}

class _ScanHomeState extends State<ScanHome> {
  Future<List<Json>>? catalog;

  // A block body: setState rejects a callback that returns the Future.
  void showCatalog(Future<List<Json>> loading) => setState(() {
    catalog = loading;
  });

  Future<void> enterBetaKey() async {
    final key = await showDialog<String>(
      context: context,
      builder: (_) => const BetaKeyDialog(),
    );
    if (key == null || !mounted) return;
    if (!BetaKey.isWellFormed(key)) {
      showMessage(context, 'Check the access key and try again.');
      return;
    }
    final api = context.read<ReboundApi>();
    final old = api.betaToken;
    api.betaToken = key;
    try {
      final loaded = await api.catalog();
      await BetaKey.write(key);
      if (mounted) showCatalog(Future.value(loaded));
    } catch (e) {
      api.betaToken = old;
      if (mounted) showMessage(context, '$e');
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    catalog ??= context.read<ReboundApi>().catalog();
  }

  void edit([Json? product]) => Navigator.of(
    context,
  ).push(MaterialPageRoute(builder: (_) => FormulaScreen(candidate: product)));
  Future<void> barcode() async {
    final code = await Navigator.of(
      context,
    ).push<String>(MaterialPageRoute(builder: (_) => const BarcodeScreen()));
    if (code == null || !mounted) return;
    await Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => LookupScreen(barcode: code)));
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
    children: [
      Text(
        'Meet your skincare.\nUnderstand your choices.',
        style: Theme.of(context).textTheme.headlineLarge,
      ),
      const SizedBox(height: 12),
      const Text(
        'Start with a product. Explore its ingredients, see what needs a closer look, and make it personal.',
        style: TextStyle(fontSize: 16, color: ReboundColors.mutedText),
      ),
      const SizedBox(height: 26),
      FilledButton.icon(
        onPressed: barcode,
        icon: const Icon(Icons.qr_code_scanner),
        label: const Text('Scan a barcode'),
      ),
      const SizedBox(height: 12),
      OutlinedButton.icon(
        onPressed: () => edit(),
        style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
        icon: const Icon(Icons.photo_camera_outlined),
        label: const Text('Photograph or enter ingredients'),
      ),
      const SizedBox(height: 22),
      const Card(
        child: Padding(
          padding: EdgeInsets.all(18),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.auto_awesome_outlined),
              SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Beta access uses an invitation key. Your skin profile and saved results are stored on this device.',
                ),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 12),
      Text(
        'Explore source-checked formulas',
        style: Theme.of(context).textTheme.titleLarge,
      ),
      const SizedBox(height: 6),
      const Text(
        'A starting collection. Always compare with the label on your own product.',
      ),
      const SizedBox(height: 16),
      FutureBuilder<List<Json>>(
        future: catalog,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            final error = snapshot.error;
            return SectionCard(
              children: [
                Text('$error'),
                if (error is ApiFailure && error.unauthorized)
                  TextButton(
                    onPressed: enterBetaKey,
                    child: const Text('Enter beta access key'),
                  ),
                TextButton(
                  onPressed: () =>
                      showCatalog(context.read<ReboundApi>().catalog()),
                  child: const Text('Retry catalog'),
                ),
              ],
            );
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          return Column(
            children: snapshot.data!
                .map(
                  (p) => Card(
                    child: ListTile(
                      contentPadding: const EdgeInsets.all(16),
                      leading: const CircleAvatar(
                        child: Icon(Icons.spa_outlined),
                      ),
                      title: Text(p['name'] as String),
                      subtitle: Text('${p['brand']} · label information'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => edit(p),
                    ),
                  ),
                )
                .toList(),
          );
        },
      ),
      const SizedBox(height: 8),
      const Text(
        'Suitability numbers will appear after scientific review. Ingredient identification and your explicit avoidance checks are available now.',
        style: TextStyle(color: ReboundColors.mutedText),
      ),
    ],
  );
}

class BetaKeyDialog extends StatefulWidget {
  const BetaKeyDialog({super.key});
  @override
  State<BetaKeyDialog> createState() => _BetaKeyDialogState();
}

class _BetaKeyDialogState extends State<BetaKeyDialog> {
  final controller = TextEditingController();
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Enter beta access key'),
    content: TextField(
      controller: controller,
      autofocus: true,
      autocorrect: false,
      decoration: const InputDecoration(labelText: 'Access key'),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, controller.text.trim()),
        child: const Text('Continue'),
      ),
    ],
  );
}
