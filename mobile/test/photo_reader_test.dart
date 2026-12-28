import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart';
import 'package:image_picker/image_picker.dart';
import 'package:rebound_v2/photo_reader.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// The picture that is sent for one that is red above and blue below.
  Future<(Image, String)> sent(
    int width,
    int height, {
    void Function(ExifData exif)? details,
  }) async {
    final picture = Image(width: width, height: height);
    fillRect(
      picture,
      x1: 0,
      y1: 0,
      x2: width,
      y2: height ~/ 2,
      color: ColorRgb8(255, 0, 0),
    );
    fillRect(
      picture,
      x1: 0,
      y1: height ~/ 2,
      x2: width,
      y2: height,
      color: ColorRgb8(0, 0, 255),
    );
    details?.call(picture.exif);
    final folder = Directory.systemTemp.createTempSync('rebound-send');
    addTearDown(() => folder.deleteSync(recursive: true));
    final file = File('${folder.path}/label.jpg')
      ..writeAsBytesSync(encodeJpg(picture));
    final bytes = await photoToSend(XFile(file.path));
    return (decodeJpg(bytes)!, String.fromCharCodes(bytes));
  }

  test('a photo is sent upright and without its details', () async {
    final (picture, bytes) = await sent(
      400,
      300,
      details: (exif) {
        exif.imageIfd
          ..orientation = 6
          ..make = 'Camera maker';
        exif.gpsIfd.setGpsLocation(latitude: 52.5, longitude: 13.4);
      },
    );
    expect((picture.width, picture.height), (300, 400));
    // Turned clockwise, what was above is now on the right.
    expect(picture.getPixel(250, 200).r, greaterThan(200));
    expect(picture.getPixel(50, 200).b, greaterThan(200));
    expect(picture.exif.isEmpty, isTrue);
    expect(bytes, isNot(contains('Exif')));
    expect(bytes, isNot(contains('Camera maker')));
  });

  test('a photo is no larger than the AI can use', () async {
    for (final (width, height, expected) in [
      (4000, 1000, (2576, 644)),
      (2400, 2400, (1894, 1894)),
      (800, 600, (800, 600)),
    ]) {
      final (picture, _) = await sent(width, height);
      expect((picture.width, picture.height), expected);
      final red = picture.getPixel(picture.width ~/ 2, 10);
      expect(red.r, greaterThan(200));
      expect(red.b, lessThan(60));
    }
  });
}
