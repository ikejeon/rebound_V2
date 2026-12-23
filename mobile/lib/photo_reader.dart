import 'dart:io';
import 'dart:math';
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
Future<PhotoText> readPhotoText(XFile photo) async {
  final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
  try {
    final found = await recognizer.processImage(
      InputImage.fromFilePath(photo.path),
    );
    return PhotoText(
      readingOrder([
        for (final block in found.blocks)
          for (final line in block.lines) PhotoLine(line.text, _corners(line)),
      ]),
    );
  } finally {
    await recognizer.close();
    _discard(photo);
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
