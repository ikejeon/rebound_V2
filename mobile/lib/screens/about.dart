import 'package:flutter/material.dart';
import '../widgets.dart';

/// What Rebound does, what it does with personal data, and its sources.
class AboutScreen extends StatelessWidget {
  /// Where a problem can be reported, as a https: or mailto: address; set for
  /// release builds.
  final String support;
  const AboutScreen({
    super.key,
    this.support = const String.fromEnvironment('SUPPORT_URL'),
  });

  /// Where the owner has published docs/PRIVACY.md; set for release builds.
  static const _policy = String.fromEnvironment('PRIVACY_URL');
  static const _glossary = 'http://data.europa.eu/eli/dec_impl/2022/677/oj';

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('How Rebound works')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        children: [
          const Heading('What it checks'),
          const SectionCard(
            children: [
              Text(
                'Rebound reads an ingredient list, recognizes the names, and tells you if any of them is one you avoid.',
              ),
              SizedBox(height: 10),
              Text(
                'If you ask, it also explains what the ingredients are known for. AI writes these explanations from pages by health agencies and research libraries, and each one links to its sources. They can still be wrong.',
              ),
              SizedBox(height: 10),
              Text(
                'Rebound doesn\'t give medical advice and can\'t tell you how your skin will react. If you have an allergy or a skin condition, check the product itself and ask a doctor or pharmacist.',
              ),
            ],
          ),
          const Heading('Why there is no score'),
          const SectionCard(
            children: [
              Text(
                'We won\'t rate a product until scientists have reviewed how the rating is worked out. An ingredient list doesn\'t show amounts, so a number today would be a guess.',
              ),
            ],
          ),
          const Heading('Your privacy'),
          const SectionCard(
            children: [
              _Point(
                Icons.phone_iphone,
                'Your skin profile, saved products and unfinished lists are kept on this phone, and in your own backup if you make one. Delete them at any time under “Your skin”.',
              ),
              _Point(
                Icons.photo_camera_outlined,
                'Photos are read on this phone and not sent, unless you turn on “Read photos with AI”. The text reader is made by Google, which receives technical details such as the phone model and errors, but not your photo or its text.',
              ),
              _Point(
                Icons.add_photo_alternate_outlined,
                'Only if you turn that on: your photo of a label goes through Rebound to an AI service in the US, Anthropic, which normally deletes it within 30 days. Where and when it was taken is removed first, and Rebound keeps neither the photo nor the list. Turn it off at any time where you take the photo.',
              ),
              _Point(
                Icons.cloud_outlined,
                'To check a label, its text and your skin profile are sent to Rebound. They are used for that check and not kept. Names are also sent as you type them, to check the spelling and suggest matches.',
              ),
              _Point(
                Icons.auto_awesome_outlined,
                'Only if you ask for an explanation: ingredient names go to a search service, Tavily. The ingredients and your skin profile go to an AI service based in China, DeepSeek. Both handle them under their own terms.',
              ),
              _Point(
                Icons.inventory_2_outlined,
                'General ingredient research is kept to answer the next person faster. It never includes your profile or the product name.',
              ),
            ],
          ),
          if (_policy.isNotEmpty)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => openPage(context, _policy),
                child: const Text('Read the full privacy policy'),
              ),
            ),
          if (support.isNotEmpty)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => openPage(context, support, email: true),
                child: const Text('Report a problem'),
              ),
            ),
          const Heading('Where names come from'),
          SectionCard(
            children: [
              const Text(
                'Ingredient names come from the European Union\'s glossary of common ingredient names (© European Union, CC BY 4.0, adapted) and the US FDA\'s substance registry.',
              ),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: () => openPage(context, _glossary),
                child: const Text('Open the EU glossary'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: () =>
                showLicensePage(context: context, applicationName: 'Rebound'),
            child: const Text('Open-source licenses'),
          ),
        ],
      ),
    ),
  );
}

class _Point extends StatelessWidget {
  final IconData icon;
  final String text;
  const _Point(this.icon, this.text);
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 22, color: Theme.of(context).colorScheme.primary),
        const SizedBox(width: 14),
        Expanded(child: Text(text)),
      ],
    ),
  );
}
