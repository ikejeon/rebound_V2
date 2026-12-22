import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'models.dart';

void showMessage(BuildContext context, String message) => ScaffoldMessenger.of(
  context,
).showSnackBar(SnackBar(content: Text(message)));

/// Opens a web source outside the app; false when it cannot be opened.
Future<bool> openSource(String? url) async {
  final uri = Uri.tryParse(url ?? '');
  if (uri == null || !['http', 'https'].contains(uri.scheme)) return false;
  try {
    return await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {
    return false;
  }
}

class ErrorText extends StatelessWidget {
  final String message;
  const ErrorText(this.message, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Text(
      message,
      style: TextStyle(color: Theme.of(context).colorScheme.error),
    ),
  );
}

/// A card whose children are stacked from the leading edge.
class SectionCard extends StatelessWidget {
  final List<Widget> children;
  final Color? color;
  final double padding;
  const SectionCard({
    super.key,
    required this.children,
    this.color,
    this.padding = 16,
  });
  @override
  Widget build(BuildContext context) => Card(
    color: color,
    child: Padding(
      padding: EdgeInsets.all(padding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      ),
    ),
  );
}

/// A dropdown over a map of API values to display labels.
class LabelDropdown extends StatelessWidget {
  final String label;
  final Map<String, String> options;
  final String value;
  final ValueChanged<String>? onChanged;
  const LabelDropdown({
    super.key,
    required this.label,
    required this.options,
    required this.value,
    required this.onChanged,
  });
  @override
  Widget build(BuildContext context) => DropdownButtonFormField<String>(
    initialValue: value,
    isExpanded: true,
    decoration: InputDecoration(labelText: label),
    items: [
      for (final MapEntry(:key, value: text) in options.entries)
        DropdownMenuItem(value: key, child: Text(text)),
    ],
    onChanged: onChanged == null ? null : (value) => onChanged!(value!),
  );
}

/// Buttons for each cited source that is present in [sources].
class SourceLinks extends StatelessWidget {
  final List<String> ids;
  final List<Json> sources;
  final ValueChanged<Json> onOpen;
  const SourceLinks({
    super.key,
    required this.ids,
    required this.sources,
    required this.onOpen,
  });
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final id in ids)
        if (sources.where((s) => s['id'] == id).firstOrNull case final source?)
          TextButton(
            onPressed: () => onOpen(source),
            child: Text('Source: ${source['title']}'),
          ),
    ],
  );
}

Future<void> showSourceSheet(
  BuildContext context, {
  required String title,
  required List<String> details,
  required VoidCallback onOpen,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  builder: (context) => SafeArea(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleLarge),
          for (final detail in details) ...[
            const SizedBox(height: 12),
            Text(detail),
          ],
          TextButton(
            onPressed: onOpen,
            child: const Text('Read original source'),
          ),
        ],
      ),
    ),
  ),
);
