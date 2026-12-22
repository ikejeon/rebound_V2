import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../api.dart';
import '../models.dart';
import 'formula.dart';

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
                onPressed: () => setState(() {
                  lookup = context.read<ReboundApi>().lookup(widget.barcode);
                }),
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
