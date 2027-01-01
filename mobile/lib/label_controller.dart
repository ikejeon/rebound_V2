import 'package:flutter/material.dart';
import 'label_text.dart';
import 'theme.dart';

/// An ingredient list that underlines the names Rebound does not know.
class LabelController extends TextEditingController {
  LabelController({super.text});

  List<String> _unknown = const [];
  set unknown(List<String> names) {
    _unknown = names;
    notifyListeners();
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final names = [
      for (final name in _unknown)
        if (entryPattern(name) case final entry when entry.hasMatch(text))
          entry.pattern,
    ]..sort((a, b) => b.length - a.length);
    // A keyboard marks the word it is still changing, which must stay visible.
    if (names.isEmpty || (withComposing && value.isComposingRangeValid)) {
      return super.buildTextSpan(
        context: context,
        style: style,
        withComposing: withComposing,
      );
    }
    final spans = <TextSpan>[];
    text.splitMapJoin(
      RegExp(names.join('|')),
      onMatch: (match) {
        spans.add(
          TextSpan(
            text: match[0],
            style: TextStyle(
              decoration: TextDecoration.underline,
              decorationStyle: TextDecorationStyle.wavy,
              decorationColor: ReboundTones.of(context).check.text,
            ),
          ),
        );
        return '';
      },
      onNonMatch: (between) {
        spans.add(TextSpan(text: between));
        return '';
      },
    );
    return TextSpan(style: style, children: spans);
  }
}
