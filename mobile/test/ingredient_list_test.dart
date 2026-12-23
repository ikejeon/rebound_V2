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
}
