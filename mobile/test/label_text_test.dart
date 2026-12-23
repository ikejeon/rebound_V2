import 'package:flutter_test/flutter_test.dart';
import 'package:rebound_v2/label_text.dart';

void main() {
  void joins(String description, List<String> blocks, String expected) =>
      test(description, () => expect(joinWrappedLines(blocks), expected));

  joins(
    'a name wrapped in a separated list becomes one name',
    ['Ingredients: Water, Glycerin, Sodium\nHyaluronate, Butylene\nGlycol'],
    'Ingredients: Water, Glycerin, Sodium Hyaluronate, Butylene Glycol',
  );
  joins('a break after a separator adds nothing', [
    'Water,\nGlycerin; \n Squalane',
  ], 'Water, Glycerin; Squalane');
  joins(
    'a name broken at its own hyphen or slash gets no space',
    ['Water, PEG-\n100 Stearate, Caprylic/\nCapric Triglyceride'],
    'Water, PEG-100 Stearate, Caprylic/Capric Triglyceride',
  );
  joins(
    'one ingredient per line stays that way',
    ['Water\n1,2-Hexanediol\nCamellia Sinensis (Green Tea, Leaf) Extract'],
    'Water\n1,2-Hexanediol\nCamellia Sinensis (Green Tea, Leaf) Extract',
  );
  joins(
    'text after the end of the list stays apart',
    ['Water, Benzyl\nAlcohol, Fragrance.\nDirections: apply daily'],
    'Water, Benzyl Alcohol, Fragrance.\nDirections: apply daily',
  );
  joins('separate blocks stay apart', [
    'Water, Fragrance',
    'Distributed by Example, NY',
  ], 'Water, Fragrance\nDistributed by Example, NY');
  joins('no recognized text gives no text', [], '');
}
