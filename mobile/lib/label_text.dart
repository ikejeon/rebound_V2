import 'package:flutter/services.dart';
import 'ingredient_list.dart';

/// Separates ingredients, unlike the comma inside a name such as 1,2-Hexanediol.
final _separator = RegExp(r';|(?<!\d),|,(?!\d)');
final _parenthetical = RegExp(r'[(\[][^()\[\]]*[)\]]');

/// The text in a photo of a package, and the part that is its ingredient list.
class PhotoText {
  final String all;
  final String list;
  const PhotoText._(this.all, this.list);

  /// Reads [paragraphs] in the order they are printed.
  factory PhotoText(List<String> paragraphs) {
    final all = joinWrappedLines(paragraphs).trim();
    final list = joinWrappedLines(findIngredientLists(paragraphs)).trim();
    return PhotoText._(all, list.isEmpty ? all : list);
  }
}

/// Rejoins ingredient names that a photographed label wraps onto the next line.
///
/// The API ends an ingredient at every line break, which is right for a label
/// with one ingredient per line. In a separated list, a break only means that
/// the printed line was full. Text blocks, and anything after a full stop, stay
/// on their own lines so that directions cannot merge into an ingredient.
String joinWrappedLines(Iterable<String> blocks) =>
    blocks.map(_joinBlock).join('\n');

/// Tidies a label as it is pasted, so the user confirms the text that is sent.
class PastedLabelFormatter extends TextInputFormatter {
  const PastedLabelFormatter();
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final text = newValue.text;
    final end = newValue.selection.end;
    final start = oldValue.selection.isValid ? oldValue.selection.start : 0;
    if (end - start < 2 ||
        !text.substring(start, end).contains('\n') ||
        !text.startsWith(oldValue.text.substring(0, start))) {
      return newValue;
    }
    final pasted = joinWrappedLines([text.substring(start, end)]);
    return TextEditingValue(
      text: text.replaceRange(start, end, pasted),
      selection: TextSelection.collapsed(offset: start + pasted.length),
    );
  }
}

/// Splits names pasted together, one per line or separated by commas.
List<String> splitNames(String text) => [
  for (final line in text.split('\n'))
    for (final name in line.split(_separator))
      if (name.trim() case final name when name.isNotEmpty) name,
];

/// Adds the [names] that are not on the [label] yet, at its end.
String addNames(String label, Iterable<String> names) {
  final start = label.replaceFirst(RegExp(r'[\s,;.]+$'), '');
  final listed = {for (final name in splitNames(start)) name.toLowerCase()};
  return [
    if (start.isNotEmpty) start,
    for (final name in names)
      if (listed.add(name.toLowerCase())) name,
  ].join(', ');
}

String _joinBlock(String block) {
  if (!block.replaceAll(_parenthetical, '').contains(_separator)) return block;
  final joined = StringBuffer();
  var gap = '';
  for (final line in block.split('\n').map((line) => line.trim())) {
    if (line.isEmpty) continue;
    joined
      ..write(gap)
      ..write(line);
    gap = switch (line[line.length - 1]) {
      '.' => '\n',
      '-' || '/' => '',
      _ => ' ',
    };
  }
  return joined.toString();
}
