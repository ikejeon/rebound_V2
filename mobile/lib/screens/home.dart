import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../api.dart';
import '../app_state.dart';
import '../models.dart';
import 'capture.dart';
import 'formula.dart';
import 'profile.dart';
import 'result.dart';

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
  Future<void> enterBetaKey() async {
    final controller = TextEditingController();
    final key = await showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Enter beta access key'),
        content: TextField(
          controller: controller,
          autofocus: true,
          autocorrect: false,
          decoration: const InputDecoration(labelText: 'Access key'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, controller.text.trim()),
            child: const Text('Continue'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (key == null || !mounted) return;
    if (!RegExp(r'^[A-Za-z0-9_-]{43}$').hasMatch(key)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Check the access key and try again.')),
      );
      return;
    }
    final api = context.read<ReboundApi>();
    final old = api.betaToken;
    api.betaToken = key;
    try {
      final loaded = await api.catalog();
      await const FlutterSecureStorage().write(key: 'beta_token', value: key);
      if (mounted) setState(() => catalog = Future.value(loaded));
    } catch (e) {
      api.betaToken = old;
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$e')));
      }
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
        style: TextStyle(fontSize: 16, color: Color(0xFF59645D)),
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
            return Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${snapshot.error}'),
                    if ('$snapshot'.contains('beta access key') ||
                        '${snapshot.error}'.contains('beta access key'))
                      TextButton(
                        onPressed: enterBetaKey,
                        child: const Text('Enter beta access key'),
                      ),
                    TextButton(
                      onPressed: () => setState(
                        () => catalog = context.read<ReboundApi>().catalog(),
                      ),
                      child: const Text('Retry catalog'),
                    ),
                  ],
                ),
              ),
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
        style: TextStyle(color: Color(0xFF59645D)),
      ),
    ],
  );
}

class LookupScreen extends StatefulWidget {
  final String barcode;
  const LookupScreen({super.key, required this.barcode});
  @override
  State<LookupScreen> createState() => _LookupScreenState();
}

class _LookupScreenState extends State<LookupScreen> {
  late Future<List<Json>> lookup;
  @override
  void initState() {
    super.initState();
    lookup = context.read<ReboundApi>().lookup(widget.barcode);
  }

  void edit([Json? candidate]) => Navigator.push(
    context,
    MaterialPageRoute(builder: (_) => FormulaScreen(candidate: candidate)),
  );
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Find your formula')),
    body: FutureBuilder<List<Json>>(
      future: lookup,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        return ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text('Barcode ${widget.barcode}'),
            const SizedBox(height: 16),
            if (snapshot.hasError) ...[
              Text('${snapshot.error}'),
              TextButton(
                onPressed: () => setState(
                  () => lookup = context.read<ReboundApi>().lookup(
                    widget.barcode,
                  ),
                ),
                child: const Text('Try lookup again'),
              ),
            ],
            if (!snapshot.hasError && snapshot.data!.isEmpty) ...[
              Text(
                'This product is new to Rebound.',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 12),
              const Text(
                'You can still use its ingredient label. A missing barcode is not a product judgment.',
              ),
            ],
            ...?snapshot.data?.map(
              (p) => Card(
                child: ListTile(
                  title: Text(p['name']),
                  subtitle: Text(
                    '${p['brand']} · ${p['retrievedAt']}\nConfirm this is your version.',
                  ),
                  isThreeLine: true,
                  onTap: () => edit(p),
                ),
              ),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: () => edit(),
              icon: const Icon(Icons.edit_note),
              label: const Text('Use my ingredient label'),
            ),
          ],
        );
      },
    ),
  );
}

class SavedScreen extends StatefulWidget {
  const SavedScreen({super.key});
  @override
  State<SavedScreen> createState() => _SavedScreenState();
}

class _SavedScreenState extends State<SavedScreen> {
  final Set<String> selected = {};
  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final choices = state.saved.where((s) => selected.contains(s.id)).toList();
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text('Your shelf', style: Theme.of(context).textTheme.headlineLarge),
        const SizedBox(height: 8),
        const Text(
          'Saved assessments are snapshots of the formula, profile, and evidence used at the time.',
        ),
        const SizedBox(height: 16),
        if (state.saved.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'Save your first assessment to keep it here, including when you are offline.',
              ),
            ),
          ),
        ...state.saved.map(
          (r) => Card(
            child: ListTile(
              leading: Checkbox(
                value: choices.contains(r),
                onChanged: (value) => setState(() {
                  if (value == true) {
                    if (choices.length < 2) selected.add(r.id);
                  } else {
                    selected.remove(r.id);
                  }
                }),
              ),
              title: Text(r.name),
              subtitle: Text(
                r.hasConflict
                    ? 'An avoidance conflict is listed'
                    : r.scoreLabel,
              ),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => ResultScreen(result: r, saved: true),
                ),
              ),
              trailing: IconButton(
                tooltip: 'Remove from saved',
                icon: const Icon(Icons.delete_outline),
                onPressed: () async {
                  await context.read<AppState>().remove(r.id);
                  if (mounted) setState(() => selected.remove(r.id));
                },
              ),
            ),
          ),
        ),
        if (state.saved.isNotEmpty)
          FilledButton(
            onPressed: choices.length != 2
                ? null
                : () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => CompareScreen(results: choices),
                    ),
                  ),
            child: Text('Compare ${choices.length} of 2 selected'),
          ),
      ],
    );
  }
}
