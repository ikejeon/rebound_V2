import 'dart:math';

/// A line of text as the reader found it, with its corners clockwise from the
/// start of the text. A sideways or tilted line has its corners turned.
class PhotoLine {
  final String text;
  final List<Point<num>> corners;
  const PhotoLine(this.text, this.corners);
}

/// Puts the lines of a photo in reading order, as one string per paragraph.
///
/// The reader returns long lines of small print in pieces and out of order,
/// above all when the package is held sideways or is round.
List<String> readingOrder(Iterable<PhotoLine> lines) {
  final turns = <int, List<_Row>>{};
  final unplaced = <String>[];
  for (final line in lines) {
    if (line.text.trim().isEmpty) continue;
    if (_Row.of(line) case final row?) {
      (turns[row.quarterTurn] ??= []).add(row);
    } else {
      unplaced.add(line.text.trim());
    }
  }
  int letters(List<_Row> rows) =>
      rows.fold(0, (sum, row) => sum + row.text.length);
  final groups = turns.values.toList()
    ..sort((a, b) => letters(b).compareTo(letters(a)));
  return [
    for (final group in groups) ..._paragraphs(_joinRows(group)),
    ...unplaced,
  ];
}

/// A line, or several pieces of one line joined.
class _Row {
  final String text;
  final Point<double> start;
  final Point<double> end;
  final double height;
  const _Row(this.text, this.start, this.end, this.height);

  static _Row? of(PhotoLine line) {
    if (line.corners.length != 4) return null;
    final [a, b, c, d] = [
      for (final corner in line.corners)
        Point(corner.x.toDouble(), corner.y.toDouble()),
    ];
    final row = _Row(
      line.text.trim(),
      (a + d) * .5,
      (b + c) * .5,
      a.distanceTo(d),
    );
    return row.height > 0 && row.length > 0 ? row : null;
  }

  double get length => start.distanceTo(end);
  Point<double> get direction => (end - start) * (1 / length);
  int get quarterTurn {
    final angle = atan2(end.y - start.y, end.x - start.x);
    return (angle / (pi / 2)).round() % 4;
  }

  /// How far [point] is along this row, and below it.
  (double, double) locate(Point<double> point) {
    final from = point - start;
    final to = direction;
    return (from.x * to.x + from.y * to.y, from.y * to.x - from.x * to.y);
  }

  /// Whether both can be the same print: about as large, and as tilted.
  bool resembles(_Row other) {
    final ratio = height / other.height;
    final (a, b) = (direction, other.direction);
    return ratio > .55 && ratio < 1.8 && a.x * b.x + a.y * b.y > .9;
  }
}

/// Links each row to the nearest one that [distance] says can follow it.
List<List<_Row>> _chains(
  List<_Row> rows,
  double? Function(_Row row, _Row next) distance,
) {
  final pairs = [
    for (final row in rows)
      for (final next in rows)
        if (!identical(row, next) && row.resembles(next))
          if (distance(row, next) case final distance?) (distance, row, next),
  ]..sort((a, b) => a.$1.compareTo(b.$1));
  final after = <_Row, _Row>{};
  final linked = <_Row>{};
  for (final (_, row, next) in pairs) {
    if (after.containsKey(row) || !linked.add(next)) continue;
    after[row] = next;
  }
  return [
    for (final start in rows)
      if (!linked.contains(start))
        [for (_Row? row = start; row != null; row = after[row]) row],
  ];
}

/// Joins pieces that continue each other on one printed line.
List<_Row> _joinRows(List<_Row> pieces) => [
  for (final chain in _chains(pieces, _gapBetween))
    chain.reduce(
      (a, b) =>
          _Row(_joinPieces(a, b), a.start, b.end, (a.height + b.height) / 2),
    ),
];

/// The space between two pieces of one line; negative when they overlap.
double? _gapBetween(_Row row, _Row next) {
  final (along, below) = row.locate(next.start);
  final (_, above) = next.locate(row.end);
  final height = max(row.height, next.height);
  final gap = along - row.length;
  if (min(below.abs(), above.abs()) > height * .45) return null;
  if (max(below.abs(), above.abs()) > height * .8) return null;
  if (gap > height) return null;
  if (gap < -min(row.length, next.length) * .5) return null;
  return gap.abs();
}

/// Pieces of one line can overlap, so that both hold the same few letters.
String _joinPieces(_Row a, _Row b) {
  final (along, _) = a.locate(b.start);
  final overlap = (a.length - along) / (a.length / a.text.length);
  if (overlap < 1.5) return '${a.text} ${b.text}';
  final guess = overlap.round();
  final most = min(min(a.text.length, b.text.length), guess + 5);
  var best = 0;
  var fewest = .5;
  for (var size = max(2, guess - 5); size <= most; size++) {
    final end = a.text.substring(a.text.length - size).toLowerCase();
    final start = b.text.substring(0, size).toLowerCase();
    var different = 0;
    for (var i = 0; i < size; i++) {
      if (end[i] != start[i]) different++;
    }
    if (different / size < fewest) {
      fewest = different / size;
      best = size;
    }
  }
  if (best == 0) return '${a.text} ${b.text}';
  // Letters at the edge of a piece are cut, so each piece gives its inner half.
  final half = best ~/ 2;
  return a.text.substring(0, a.text.length - half) +
      b.text.substring(best - half);
}

/// Groups rows that follow each other closely, from top to bottom.
List<String> _paragraphs(List<_Row> rows) {
  final longest = rows.reduce((a, b) => a.length > b.length ? a : b);
  double top(List<_Row> rows) => longest.locate(rows.first.start).$2;
  final paragraphs = _chains(rows, _dropBetween)
    ..sort((a, b) => top(a).compareTo(top(b)));
  return [
    for (final paragraph in paragraphs)
      paragraph.map((row) => row.text).join('\n'),
  ];
}

/// The distance to a line below; null when it doesn't belong with this one.
double? _dropBetween(_Row row, _Row next) {
  final (from, below) = row.locate(next.start);
  final (to, belowEnd) = row.locate(next.end);
  final height = max(row.height, next.height);
  final drop = (below + belowEnd) / 2;
  if (drop < height * .4 || drop > height * 1.8) return null;
  final shared = min(to, row.length) - max(from, 0);
  return shared < min(row.length, next.length) * .4 ? null : drop;
}
