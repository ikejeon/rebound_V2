import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'models.dart';
import 'theme.dart';

void showMessage(
  BuildContext context,
  String message, {
  SnackBarAction? action,
}) => ScaffoldMessenger.of(context)
  ..hideCurrentSnackBar()
  ..showSnackBar(
    SnackBar(
      content: Text(message),
      action: action,
      persist: false,
      duration: Duration(seconds: action == null ? 4 : 7),
    ),
  );

/// Opens a web page outside the app, or the [email] app for an address, and
/// says so when it cannot be opened.
Future<void> openPage(
  BuildContext context,
  String? url, {
  bool email = false,
}) async {
  final uri = Uri.tryParse(url ?? '');
  final mail = email && uri?.scheme == 'mailto';
  var opened = false;
  if (uri != null && (mail || ['http', 'https'].contains(uri.scheme))) {
    try {
      opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      // Reported below, like a device with no browser.
    }
  }
  if (!opened && context.mounted) {
    showMessage(
      context,
      mail
          ? 'We couldn\'t open your email app. Write to ${uri!.path}.'
          : 'This page could not be opened.',
    );
  }
}

/// Opens Rebound's page in the phone's settings, where the camera is allowed.
class SettingsButton extends StatelessWidget {
  const SettingsButton({super.key});

  Future<void> _open(BuildContext context) async {
    try {
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        await launchUrl(Uri.parse('app-settings:'));
      } else {
        await const MethodChannel('rebound/settings').invokeMethod('open');
      }
    } catch (_) {
      if (context.mounted) {
        showMessage(context, 'Open your phone\'s Settings and find Rebound.');
      }
    }
  }

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    onPressed: () => _open(context),
    icon: const Icon(Icons.settings_outlined),
    label: const Text('Open Settings'),
  );
}

class ErrorText extends StatelessWidget {
  final String message;
  const ErrorText(this.message, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Semantics(
      liveRegion: true,
      child: Text(
        message,
        style: TextStyle(color: Theme.of(context).colorScheme.error),
      ),
    ),
  );
}

/// Secondary text that explains the control or heading next to it.
class Hint extends StatelessWidget {
  final String text;
  const Hint(this.text, {super.key});
  @override
  Widget build(BuildContext context) =>
      Text(text, style: Theme.of(context).textTheme.bodySmall);
}

/// A section heading with an optional line of explanation.
class Heading extends StatelessWidget {
  final String text;
  final String? hint;
  const Heading(this.text, {super.key, this.hint});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 20, bottom: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(text, style: Theme.of(context).textTheme.titleLarge),
        ),
        if (hint case final hint?) ...[const SizedBox(height: 4), Hint(hint)],
      ],
    ),
  );
}

/// A card whose children are stacked from the leading edge.
class SectionCard extends StatelessWidget {
  final List<Widget> children;
  final double padding;
  const SectionCard({super.key, required this.children, this.padding = 18});
  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: EdgeInsets.all(padding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    ),
  );
}

/// A small spinner with a line that says what is happening.
class Working extends StatelessWidget {
  final String text;
  const Working(this.text, {super.key});
  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox.square(
          dimension: 20,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
        const SizedBox(width: 14),
        Flexible(child: Text(text)),
      ],
    ),
  );
}

/// The icon and tone of a [Verdict], which never relies on color alone.
extension VerdictLook on Verdict {
  IconData get icon => switch (this) {
    Verdict.avoid => Icons.block,
    Verdict.check => Icons.help_outline,
    Verdict.partial => Icons.rule,
    Verdict.changed => Icons.update,
    Verdict.clear => Icons.check_circle_outline,
    Verdict.noList => Icons.list_alt,
  };
  Tone tone(BuildContext context) {
    final tones = ReboundTones.of(context);
    return switch (this) {
      Verdict.avoid => tones.avoid,
      Verdict.check || Verdict.changed => tones.check,
      Verdict.clear => tones.clear,
      Verdict.partial || Verdict.noList => tones.neutral,
    };
  }
}

/// A round badge that shows a [Verdict] in a list.
class VerdictBadge extends StatelessWidget {
  final Verdict verdict;
  const VerdictBadge(this.verdict, {super.key});
  @override
  Widget build(BuildContext context) {
    final tone = verdict.tone(context);
    return CircleAvatar(
      backgroundColor: tone.surface,
      foregroundColor: tone.text,
      child: Icon(verdict.icon, size: 22),
    );
  }
}

/// A failed load, with a way to try it again.
class RetryCard extends StatelessWidget {
  final Object? error;
  final VoidCallback onRetry;
  const RetryCard({super.key, required this.error, required this.onRetry});
  @override
  Widget build(BuildContext context) => SectionCard(
    children: [
      Text('$error'),
      const SizedBox(height: 12),
      OutlinedButton(onPressed: onRetry, child: const Text('Try again')),
    ],
  );
}

/// A product to choose from the catalog or a barcode lookup.
class ProductCard extends StatelessWidget {
  final Json product;
  final VoidCallback onTap;
  const ProductCard({super.key, required this.product, required this.onTap});
  @override
  Widget build(BuildContext context) => Card(
    child: ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
      title: Text(product['name'] as String),
      titleTextStyle: Theme.of(context).textTheme.titleMedium,
      subtitle: Text(product['brand'] as String),
      trailing: const Icon(Icons.chevron_right),
      onTap: onTap,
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

/// Opens a sheet of web sources; hidden when none of [ids] is known.
class SourcesButton extends StatelessWidget {
  final List<String> ids;
  final List<Json> sources;
  const SourcesButton({super.key, required this.ids, required this.sources});
  @override
  Widget build(BuildContext context) {
    final cited = sources.where((s) => ids.contains(s['id'])).toList();
    if (cited.isEmpty) return const SizedBox.shrink();
    return Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        style: TextButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 4),
        ),
        onPressed: () => showSources(context, cited),
        icon: const Icon(Icons.menu_book_outlined, size: 18),
        label: Text(count(cited.length, 'source')),
      ),
    );
  }
}

/// Each source has a `title`, a `url` and the text it supports as `excerpt`.
Future<void> showSources(BuildContext context, List<Json> sources) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (context) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: sources.length == 1 ? 0.5 : 0.75,
        maxChildSize: 0.95,
        builder: (context, scroll) => ListView(
          controller: scroll,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          children: [
            Text(
              sources.length == 1 ? 'Source' : 'Sources',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 12),
            for (final source in sources)
              SectionCard(
                children: [
                  Text(
                    source['title'] as String,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 4),
                  Hint(
                    [
                      ?Uri.tryParse(source['url'] as String? ?? '')?.host,
                      if (formatDate(source['retrievedAt']) case final date?)
                        'read $date',
                    ].join(' · '),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    source['excerpt'] as String? ?? '',
                    maxLines: 8,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: () =>
                        openPage(context, source['url'] as String?),
                    icon: const Icon(Icons.open_in_new, size: 18),
                    label: const Text('Open the page'),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
