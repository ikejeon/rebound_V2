import 'package:flutter_test/flutter_test.dart';
import 'package:rebound_v2/ingredient_list.dart';
import 'package:rebound_v2/label_text.dart';

void main() {
  void finds(String description, List<String> paragraphs, List<String> lists) =>
      test(description, () => expect(findIngredientLists(paragraphs), lists));

  const list = 'Water, Glycerin, Shea Butter, Mica';
  finds(
    'the list after its heading, and nothing around it',
    [
      'GLOW Cream\nYour skin, but softer',
      'Directions: apply daily.\nIngredients: $list.\nDistributed by Example, NY 10001',
      'Questions? Call 1-800-555-0100',
    ],
    ['$list.'],
  );
  for (final heading in [
    'INGREDIENTS:',
    'Ingredients/Ingrédients:',
    'lngredlents;',
    'NGREDIENTS:',
    'INGREDIENTS (INCI):',
    'Ingredientes:',
    'nedients/Ingrédients:',
    'Inactive ingredients',
  ]) {
    finds('the heading "$heading"', ['$heading $list'], [list]);
  }
  finds(
    'both lists of a set',
    ['Shampoo ingredients: $list', 'Mask Ingredients: Talc, Silica, Kaolin'],
    [list, 'Talc, Silica, Kaolin'],
  );
  finds(
    'active ingredients without their amounts and purposes',
    [
      'Drug Facts\nActive ingredients Purpose\nAvobenzone 3% Sunscreen\nHomosalate 10% Sunscreen\nUses helps prevent sunburn',
      'Inactive ingredients $list',
    ],
    ['Avobenzone, Homosalate', list],
  );
  finds(
    'a list whose heading is missing',
    ['For soft skin', 'Water, Glycerin, Shea Butter,\nMica, Talc, Silica'],
    ['Water, Glycerin, Shea Butter,\nMica, Talc, Silica'],
  );
  finds(
    'the rest of a list that is printed or read apart, but no address',
    [
      'Talc, Silica, Kaolin',
      'Ingredients: $list',
      'Titanium Dioxide. Limonene, Linalool',
      'Example Beauty, 12 Main Street, New York, NY 10001',
    ],
    [list, 'Titanium Dioxide. Limonene, Linalool'],
  );
  for (final claim in [
    'Paraben-free, sulfate-free, fragrance-free',
    'Paraben free. Sulfate & silicone free!',
    'Contains no parabens, sulfates, or fragrance',
    'Contains no parabens, sulfates,\nor fragrance.',
    'Free of parabens, sulfates and dyes.',
    'Without parabens, silicones, dyes',
    'Does not contain parabens, sulfates, dyes',
    'Doesn’t contain parabens, sulfates, dyes',
    'FREE FROM: PARABENS, SULFATES, SILICONES, MINERAL OIL, DYES',
    'No parabens, sulfates, or fragrance',
    'NO PARABENS, NO SULFATES, NO PHTHALATES, NO SILICONES, NO DYES',
    'No parabens • No sulfates • No dyes',
    '0% parabens, 0% silicones, 0% dyes',
  ]) {
    final name = claim.replaceAll('\n', ' ');
    finds('no list in the claim "$name"', [claim], []);
    finds(
      'no claim after a list: "$name"',
      ['Ingredients: $list.\n$claim'],
      ['$list.'],
    );
    finds(
      'no claim beside a list: "$name"',
      ['Ingredients: $list', claim],
      [list],
    );
    finds(
      'the list after the claim "$name"',
      ['$claim\nIngredients: $list'],
      [list],
    );
  }
  finds(
    'every ingredient around a claim',
    [
      'Ingredients (paraben-free): Water, Avena Sativa (Gluten-Free Oat) Flour, Rose Water (free from alcohol), Mica (talc-free), Fragrance. Paraben-free. May contain: Yellow No. 5, Iron Oxides',
    ],
    [
      'Water, Avena Sativa (Gluten-Free Oat) Flour, Rose Water, Mica, Fragrance. May contain: Yellow No. 5, Iron Oxides',
    ],
  );
  for (final (label, list) in [
    (
      'Active ingredients: Avobenzone 3.0% Sunscreen\nHomosalate 10.0% Sunscreen\nInactive ingredients: Water, Mica, Talc',
      'Avobenzone, Homosalate',
    ),
    (
      'Active ingredient: Benzoyl peroxide 10.0% Acne treatment\nInactive ingredients: Water, Mica, Talc',
      'Benzoyl peroxide',
    ),
  ]) {
    finds('the amounts in "$list"', [label], [list, 'Water, Mica, Talc']);
  }
  for (final list in [
    'Water, SD Alcohol 40.0% w/w, Fragrance, Mica',
    'Water, Niacinamide 5,0 % Zinc PCA, Fragrance, Mica',
    'Water, Mica, FD&C Yellow\nNo S, Fragrance, Talc',
  ]) {
    finds('no claim in "$list"', ['Ingredients: $list'], [list]);
  }
  finds(
    'the names after two headings in a row',
    ['Ingredients: Inactive ingredients: $list'],
    [list],
  );
  finds(
    'the words of a claim that is printed as a column',
    ['Ingredients: $list\nFree from:\nParabens\nSulfates\nDyes'],
    ['$list\nFree from:\nParabens\nSulfates\nDyes'],
  );
  // The two parts of a hair dye are numbered, and "No 1:" is easily misread.
  finds(
    'a list after a number that reads like "no"',
    [
      'Ingredients: No k $list, Panthenol, Allantoin, Carbomer, Menthol, Alcohol',
    ],
    ['No k $list, Panthenol, Allantoin, Carbomer, Menthol, Alcohol'],
  );
  finds(
    'names apart where a claim is elsewhere',
    ['Ingredients: Hydrolyzed Prot., Water, Glycerin, Mica.\nParaben-free'],
    ['Hydrolyzed Prot., Water, Glycerin, Mica.'],
  );
  test('reads long text without a wait', () {
    final watch = Stopwatch()..start();
    for (final part in ['a and ', 'paraben-free ', 'no ', '\n', ' ', ', . ']) {
      findIngredientLists(['paraben-free ${part * (12000 ~/ part.length)}']);
    }
    expect(watch.elapsedMilliseconds, lessThan(1500));
  });
  finds('no list in advertising', [
    'Made with the best ingredients for your skin, hair, and nails',
    'Gentle, soft, and kind to the skin that you live in, every day',
  ], []);

  test('without a list, all the text is offered', () {
    final read = PhotoText(['Water Glycerin\nMica', 'GLOW']);
    expect(read.list, 'Water Glycerin\nMica\nGLOW');
    expect(read.all, read.list);
    expect(PhotoText([]).all, isEmpty);
  });

  test('names that wrap inside a list are joined', () {
    final read = PhotoText(['GLOW', 'Ingredients: Water, Shea\nButter, Mica']);
    expect(read.list, 'Water, Shea Butter, Mica');
    expect(read.all, 'GLOW\nIngredients: Water, Shea Butter, Mica');
  });

  group('a photo that is turned', () {
    const list = 'Ingredients: Water, Glycerin, Squalane, Mica, Panthenol';
    Future<(PhotoText, List<int>)> read(Map<int, List<String>> texts) async {
      final turns = <int>[];
      final text = await PhotoText.turning([0, 1, 3, 2], (turn) async {
        turns.add(turn);
        return texts[turn] ?? (throw const FormatException('no picture'));
      });
      return (text, turns);
    }

    test('is read once when the list is upright', () async {
      final (text, turns) = await read({
        0: [list],
      });
      expect(text.list, startsWith('Water, Glycerin'));
      expect(turns, [0]);
    });

    test('is turned until the list shows up', () async {
      final (text, turns) = await read({
        0: ['GENTLE DAILY CREAM', 'G.'],
        1: ['(D', 'O'],
        3: [list],
      });
      expect(text.list, startsWith('Water, Glycerin'));
      expect(turns, [0, 1, 3]);
    });

    test('keeps the reading with whole words when there is no list', () async {
      final (text, turns) = await read({
        0: ['(D', 'G.'],
        1: ['Water Glycerin\nMica'],
        3: ['O'],
        2: [],
      });
      expect(text.all, 'Water Glycerin\nMica');
      expect(turns, [0, 1, 3, 2]);
    });

    test('is turned further when the front only makes claims', () async {
      final (text, turns) = await read({
        0: ['NO PARABENS, NO SULFATES, NO PHTHALATES, NO SILICONES, NO DYES'],
        1: [list],
      });
      expect(text.list, startsWith('Water, Glycerin'));
      expect(turns, [0, 1]);
    });

    test('keeps what was read when it cannot be turned', () async {
      final (text, _) = await read({
        0: ['Water Glycerin'],
      });
      expect(text.all, 'Water Glycerin');
      expect(read({}), throwsFormatException);
    });
  });
}
