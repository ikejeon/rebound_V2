import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' show join;
import 'package:rebound_v2/photo_reader.dart';

/// Reads drawn labels with the text recognizer of the phone or simulator.
///
/// It needs no camera, no network and no server. Drawn labels are sharp and
/// evenly lit, so passing says nothing about real photos.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  for (final (name, photo) in [
    ('upright', _photograph),
    ('slightly tilted', () => _photograph(angle: 4 * pi / 180)),
    ('turned to the right', () => _photograph(angle: pi / 2)),
    ('turned to the left', () => _photograph(angle: -pi / 2)),
    ('upside down', () => _photograph(angle: pi)),
    ('printed sideways', () => _photograph(list: pi / 2)),
  ]) {
    testWidgets('reads the ingredients of a label that is $name', (
      tester,
    ) async {
      await tester.runAsync(() async {
        final file = await photo();
        final read = await readPhotoText(XFile(file.path));
        // Android misreads a letter now and then, even in print this clear.
        final list = _letters(read.list);
        final missed = [
          for (final name in _ingredients)
            if (!list.contains(_letters(name))) name,
        ];
        expect(missed.length, lessThan(3), reason: 'missed $missed');
        expect(file.existsSync(), isFalse, reason: 'the photo is deleted');
      });
    });
  }
}

String _letters(String text) => text.replaceAll(RegExp(r'[^A-Za-z0-9]'), '');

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
///
/// All of it is turned by [angle], and the ingredient list by [list] as well.
Future<File> _photograph({double angle = 0, double list = 0}) async {
  const side = 3000.0;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)
    ..drawColor(const Color(0xFFF4F1EC), BlendMode.src)
    ..translate(side / 2, side / 2)
    ..rotate(angle);
  void write(String text, double size, double top) {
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
    painter
      ..paint(canvas, Offset(-950, top))
      ..dispose();
  }

  write('GENTLE DAILY CREAM', 90, -1250);
  write('Smooth over clean skin in the morning and at night.', 46, -1080);
  canvas.rotate(list);
  write('Ingredients: ${_ingredients.join(', ')}.', 46, -400);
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
