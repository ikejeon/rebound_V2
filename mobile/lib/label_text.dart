/// Separates ingredients, unlike the comma inside a name such as 1,2-Hexanediol.
final _separator = RegExp(r';|(?<!\d),|,(?!\d)');
final _parenthetical = RegExp(r'[(\[][^()\[\]]*[)\]]');

/// Rejoins ingredient names that a photographed label wraps onto the next line.
///
/// The API ends an ingredient at every line break, which is right for a label
/// with one ingredient per line. In a separated list, a break only means that
/// the printed line was full. Text blocks, and anything after a full stop, stay
/// on their own lines so that directions cannot merge into an ingredient.
String joinWrappedLines(Iterable<String> blocks) =>
    blocks.map(_joinBlock).join('\n');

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
