import 'dart:math';
import 'package:flutter_test/flutter_test.dart';
import 'package:rebound_v2/photo_layout.dart';

/// A line of print, 10 high and 6 per letter, turned by [degrees] around 0,0.
PhotoLine line(String text, double x, double y, {double degrees = 0}) {
  final turn = degrees * pi / 180;
  Point<double> at(double x, double y) =>
      Point(x * cos(turn) - y * sin(turn), x * sin(turn) + y * cos(turn));
  final right = x + text.length * 6;
  return PhotoLine(text, [
    at(x, y),
    at(right, y),
    at(right, y + 10),
    at(x, y + 10),
  ]);
}

void main() {
  for (final degrees in [0.0, 12.0, 90.0, 180.0, 270.0]) {
    test('lines are read from top to bottom at $degrees degrees', () {
      expect(
        readingOrder([
          line('Glycerin, Mica', 0, 28, degrees: degrees),
          line('Ingredients: Water,', 0, 0, degrees: degrees),
          line('Shea Butter,', 0, 14, degrees: degrees),
        ]),
        ['Ingredients: Water,\nShea Butter,\nGlycerin, Mica'],
      );
    });
  }

  test('pieces of one printed line are joined', () {
    expect(
      readingOrder([
        line('Glycerin, Mica', 95, 1),
        line('Water, Silica,', 5, 0),
        line('Talc', 5, 14),
      ]),
      ['Water, Silica, Glycerin, Mica\nTalc'],
    );
  });

  test('letters that two pieces share are kept once', () {
    // "Glyc" lies in both, and the edge of the first piece is misread.
    expect(
      readingOrder([
        line('Water, Silica, Glyo', 0, 0),
        line('Glycerin, Mica', 90, 0),
      ]),
      ['Water, Silica, Glycerin, Mica'],
    );
  });

  test('columns and larger print stay apart', () {
    final paragraphs = readingOrder([
      line('Water, Shea', 0, 0),
      line('Shake well', 200, 0),
      line('Butter, Mica', 0, 14),
      line('before use', 200, 14),
      const PhotoLine('BRAND', [
        Point(0, -60),
        Point(200, -60),
        Point(200, -20),
        Point(0, -20),
      ]),
    ]);
    expect(
      paragraphs,
      unorderedEquals([
        'BRAND',
        'Water, Shea\nButter, Mica',
        'Shake well\nbefore use',
      ]),
    );
    expect(paragraphs.first, 'BRAND');
  });

  test('no text is lost when its place is unknown', () {
    expect(readingOrder([const PhotoLine(' Water ', []), line('Mica', 0, 0)]), [
      'Mica',
      'Water',
    ]);
    expect(readingOrder([]), isEmpty);
  });
}
