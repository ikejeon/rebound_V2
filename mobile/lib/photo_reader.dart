import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' show basename, join;
import 'label_text.dart';
import 'photo_layout.dart';

/// Has the user take or choose a photo.
///
/// Small print needs most of the detail that the camera gives, also when the
/// phone is held sideways for a wide label.
Future<XFile?> pickPhoto(ImageSource source) => ImagePicker().pickImage(
  source: source,
  maxWidth: 4096,
  maxHeight: 4096,
  imageQuality: 95,
);

/// Reads the text in [photo] on this phone, then deletes the photo.
///
/// On an iPhone the recognizer doesn't read text that runs sideways or upside
/// down, as on a tube, so the photo is turned when it shows no ingredient list.
Future<PhotoText> readPhotoText(XFile photo) async {
  final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
  ui.Image? picture;
  try {
    return await PhotoText.turning(
      defaultTargetPlatform == TargetPlatform.iOS ? const [0, 1, 3, 2] : [0],
      (turn) async {
        final found = await recognizer.processImage(
          turn == 0
              ? InputImage.fromFilePath(photo.path)
              : await _turned(picture ??= await _open(photo), turn),
        );
        return readingOrder([
          for (final block in found.blocks)
            for (final line in block.lines)
              PhotoLine(line.text, _corners(line)),
        ]);
      },
    );
  } finally {
    picture?.dispose();
    await recognizer.close();
    _discard(photo);
  }
}

Future<ui.Image> _open(XFile photo) async {
  final codec = await ui.instantiateImageCodec(await photo.readAsBytes());
  try {
    return (await codec.getNextFrame()).image;
  } finally {
    codec.dispose();
  }
}

/// The [picture] turned clockwise by a number of quarter turns.
Future<InputImage> _turned(ui.Image picture, int quarterTurns) async {
  final sideways = quarterTurns.isOdd;
  final width = sideways ? picture.height : picture.width;
  final height = sideways ? picture.width : picture.height;
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder)
    ..translate(width / 2, height / 2)
    ..rotate(quarterTurns * pi / 2)
    ..drawImage(
      picture,
      ui.Offset(-picture.width / 2, -picture.height / 2),
      ui.Paint(),
    );
  final drawing = recorder.endRecording();
  final turned = await drawing.toImage(width, height);
  drawing.dispose();
  try {
    final pixels = await turned.toByteData();
    return InputImage.fromBitmap(
      bitmap: pixels!.buffer.asUint8List(),
      width: width,
      height: height,
    );
  } finally {
    turned.dispose();
  }
}

List<Point<num>> _corners(TextLine line) {
  if (line.cornerPoints.length == 4) return line.cornerPoints;
  final box = line.boundingBox;
  return [
    for (final corner in [
      box.topLeft,
      box.topRight,
      box.bottomRight,
      box.bottomLeft,
    ])
      Point(corner.dx, corner.dy),
  ];
}

/// The picker hands over a copy, which is not needed once it has been read.
///
/// On Android it also leaves a full-size copy of a library photo, under the
/// same name in a folder beside the resized `scaled_` one.
void _discard(XFile copy) {
  try {
    final resized = File(copy.path);
    final name = basename(copy.path);
    if (name.startsWith('scaled_')) {
      final original = name.substring('scaled_'.length);
      for (final folder in resized.parent.listSync().whereType<Directory>()) {
        final file = File(join(folder.path, original));
        if (file.existsSync()) file.deleteSync();
      }
    }
    resized.deleteSync();
  } on FileSystemException {
    // The system clears the app's temporary files in time.
  }
}
