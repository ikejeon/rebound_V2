import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' show join;
import 'package:rebound_v2/label_text.dart';
import 'package:rebound_v2/photo_reader.dart';

/// Reads drawn labels with the text recognizer of the phone or simulator.
///
/// It needs no camera, no network and no server. Drawn labels are sharp and
/// evenly lit, so passing says nothing about real photos.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  for (final (name, angle) in [
    ('upright', 0.0),
    ('slightly tilted', 4 * pi / 180),
    ('turned sideways', pi / 2),
  ]) {
    testWidgets('reads every ingredient of a label that is $name', (
      tester,
    ) async {
      await tester.runAsync(() async {
        final photo = await _photograph(angle);
        final read = await readPhotoText(XFile(photo.path));
        expect(splitNames(read.list), _ingredients);
        expect(read.all, contains('GENTLE DAILY CREAM'));
        expect(photo.existsSync(), isFalse, reason: 'the photo is deleted');
      });
    });
  }
}

const _ingredients = [
  'Water',
  'Glycerin',
  'Butylene Glycol',
  'Caprylic/Capric Triglyceride',
  'Niacinamide',
  '1,2-Hexanediol',
  'Cetearyl Alcohol',
  'Dimethicone',
  'Butyrospermum Parkii Butter',
  'Glyceryl Stearate',
  'Squalane',
  'Panthenol',
  'Sodium Hyaluronate',
  'Ceramide NP',
  'Cholesterol',
  'Tocopheryl Acetate',
  'Allantoin',
  'Centella Asiatica Extract',
  'Carbomer',
  'Xanthan Gum',
  'Tromethamine',
  'Ethylhexylglycerin',
  'Phenoxyethanol',
  'Potassium Sorbate',
  'Sodium Benzoate',
  'Citric Acid',
  'Disodium EDTA',
  'Fragrance',
  'Limonene',
  'Linalool',
  'Citronellol',
  'Geraniol',
];

/// Draws the back of a made-up package as a photo of 3000 x 3000 pixels.
Future<File> _photograph(double angle) async {
  const side = 3000.0;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)
    ..drawColor(const Color(0xFFF4F1EC), BlendMode.src)
    ..translate(side / 2, side / 2)
    ..rotate(angle);
  var top = -800.0;
  for (final (text, size, gap) in [
    ('GENTLE DAILY CREAM', 90.0, 90.0),
    (
      'Directions: Smooth over clean skin in the morning and at night.',
      46.0,
      70.0,
    ),
    ('Ingredients: ${_ingredients.join(', ')}.', 46.0, 70.0),
    ('Made for testing. Not a real product.', 46.0, 0.0),
  ]) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: const Color(0xFF222222),
          fontSize: size,
          height: 1.35,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: 1900);
    painter.paint(canvas, Offset(-950, top));
    top += painter.height + gap;
    painter.dispose();
  }
  final picture = recorder.endRecording();
  final image = await picture.toImage(side.toInt(), side.toInt());
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  picture.dispose();
  final folder = await Directory.systemTemp.createTemp('rebound-label');
  return File(
    join(folder.path, 'label.png'),
  ).writeAsBytes(png!.buffer.asUint8List());
}
