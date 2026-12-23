import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../api.dart';
import '../models.dart';
import '../widgets.dart';
import 'formula.dart';

class LookupScreen extends StatefulWidget {
  final String barcode;
  const LookupScreen({super.key, required this.barcode});
  @override
  State<LookupScreen> createState() => _LookupScreenState();
}

class _LookupScreenState extends State<LookupScreen> {
  late Future<List<Json>> lookup = find();

  Future<List<Json>> find() =>
      context.read<ReboundApi>().lookup(widget.barcode);

  void edit([Json? candidate]) => Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => FormulaScreen(candidate: candidate),
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Barcode')),
    body: SafeArea(
      child: FutureBuilder<List<Json>>(
        future: lookup,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final products = snapshot.data ?? const [];
          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
            children: [
              Text(
                snapshot.hasError
                    ? 'We couldn\'t look that up'
                    : products.isEmpty
                    ? 'We don\'t have this product yet'
                    : 'Is this your product?',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 8),
              if (snapshot.hasError)
                RetryCard(
                  error: snapshot.error,
                  onRetry: () => setState(() {
                    lookup = find();
                  }),
                )
              else if (products.isEmpty)
                const Text(
                  'That says nothing about the product. Photograph its ingredient list instead and Rebound will check that.',
                )
              else ...[
                const Text(
                  'Recipes change, so compare the list with the one on your package.',
                ),
                const SizedBox(height: 16),
                for (final product in products)
                  ProductCard(product: product, onTap: () => edit(product)),
              ],
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: edit,
                icon: const Icon(Icons.photo_camera_outlined),
                label: const Text('Use my ingredient list'),
              ),
              const SizedBox(height: 16),
              Hint('Barcode ${widget.barcode}'),
            ],
          );
        },
      ),
    ),
  );
}
