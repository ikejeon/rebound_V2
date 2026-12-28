import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image/image.dart' as img;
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

/// Reads the text in [photo] on this phone.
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
  }
}

/// The largest picture that the AI looks at without making it smaller.
const _longestSide = 2576;
const _mostPixels = 3588000;

/// Prepares [photo] for the AI service: upright, no larger than it can use, and
/// without the place and the other details that a camera stores in the file.
Future<Uint8List> photoToSend(XFile photo) async {
  final picture = await _open(photo);
  try {
    final small = await _draw(
      picture,
      scale: [
        1.0,
        _longestSide / max(picture.width, picture.height),
        sqrt(_mostPixels / (picture.width * picture.height)),
      ].reduce(min),
    );
    return await compute(_jpeg, small);
  } finally {
    picture.dispose();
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

Future<InputImage> _turned(ui.Image picture, int quarterTurns) async {
  final (:width, :height, :pixels) = await _draw(
    picture,
    quarterTurns: quarterTurns,
  );
  return InputImage.fromBitmap(bitmap: pixels, width: width, height: height);
}

typedef _Pixels = ({int width, int height, Uint8List pixels});

Uint8List _jpeg(_Pixels picture) => img.encodeJpg(
  img.Image.fromBytes(
    width: picture.width,
    height: picture.height,
    bytes: picture.pixels.buffer,
    numChannels: 4,
  ),
  quality: 85,
);

/// The [picture] turned clockwise by a number of quarter turns, or made smaller.
Future<_Pixels> _draw(
  ui.Image picture, {
  int quarterTurns = 0,
  double scale = 1,
}) async {
  final sideways = quarterTurns.isOdd;
  final width = ((sideways ? picture.height : picture.width) * scale).floor();
  final height = ((sideways ? picture.width : picture.height) * scale).floor();
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder)
    ..translate(width / 2, height / 2)
    ..rotate(quarterTurns * pi / 2)
    ..scale(scale)
    ..drawImage(
      picture,
      ui.Offset(-picture.width / 2, -picture.height / 2),
      ui.Paint()
        ..filterQuality = scale == 1
            ? ui.FilterQuality.none
            : ui.FilterQuality.low,
    );
  final drawing = recorder.endRecording();
  final drawn = await drawing.toImage(width, height);
  drawing.dispose();
  try {
    final pixels = await drawn.toByteData();
    return (width: width, height: height, pixels: pixels!.buffer.asUint8List());
  } finally {
    drawn.dispose();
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

/// Deletes a photo from the picker. It is a copy that has no use once it is read.
///
/// On Android it also leaves a full-size copy of a library photo, under the
/// same name in a folder beside the resized `scaled_` one.
void discardPhoto(XFile copy) {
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
