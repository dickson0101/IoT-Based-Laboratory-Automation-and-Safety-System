import 'dart:ui' as ui;
import 'dart:io';

import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

import '../logic/timetable_photo.dart';
import 'groq_client.dart';

/// The text in a photo with where each piece is (see
/// [TimetablePhoto.describeLayout]), read on the phone by ML Kit: offline,
/// no limit. Only this text is ever sent on, never the picture.
Future<String> readPhotoLayout(String imagePath) async =>
    TimetablePhoto.describeLayout(
      await readPhotoPieces(await enlargeSmall(imagePath)),
    );

/// A small picture (a screenshot of a web page, letters a few pixels
/// high) made bigger, so ML Kit can read it: it needs letters of about 16
/// pixels. The path of the bigger copy, or [imagePath] when it is big
/// enough or cannot be read.
Future<String> enlargeSmall(String imagePath) async {
  try {
    final bytes = await File(imagePath).readAsBytes();
    final probe = await (await ui.instantiateImageCodec(bytes)).getNextFrame();
    final w = probe.image.width, h = probe.image.height;
    probe.image.dispose();
    if (w >= 1400 || w <= 0) return imagePath;
    final factor = (2000 / w).clamp(1.0, 3.0);
    final codec = await ui.instantiateImageCodec(
      bytes,
      targetWidth: (w * factor).round(),
      targetHeight: (h * factor).round(),
    );
    final image = (await codec.getNextFrame()).image;
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (png == null) return imagePath;
    final out = File(
      '${Directory.systemTemp.path}/timetable-'
      '${DateTime.now().millisecondsSinceEpoch}.png',
    );
    await out.writeAsBytes(png.buffer.asUint8List(), flush: true);
    return out.path;
  } catch (_) {
    return imagePath;
  }
}

/// The lines of text in a photo with where each is, read on the phone.
Future<List<FoundText>> readPhotoPieces(String imagePath) async {
  final recognizer = TextRecognizer();
  final RecognizedText found;
  try {
    found = await recognizer.processImage(InputImage.fromFilePath(imagePath));
  } catch (_) {
    throw const GroqException('The photo could not be read. Try another one.');
  } finally {
    await recognizer.close();
  }
  final pieces = [
    for (final block in found.blocks)
      for (final line in block.lines)
        FoundText(
          line.text,
          line.boundingBox.left,
          line.boundingBox.top,
          line.boundingBox.right,
          line.boundingBox.bottom,
        ),
  ];
  if (pieces.length < 3) {
    throw const GroqException(
      'Almost no text was found. Take the photo straight on, close enough to '
      'read, in good light.',
    );
  }
  return pieces;
}

/// Reads a timetable photo: the phone finds the text, then Groq arranges
/// that text into classes.
Future<PhotoTimetable> readTimetablePhoto(
  String imagePath, {
  GroqClient? groq,
}) async {
  // Read and measured on the same (enlarged when small) picture.
  final path = await enlargeSmall(imagePath);
  final pieces = await readPhotoPieces(path);
  final ai = groq ?? GroqClient();
  final edge = await colourEdge(path, pieces);
  try {
    return await TimetablePhoto.read(pieces, ai.askForJson, edge: edge);
  } on FormatException {
    throw const GroqException('Groq answered in a way the app cannot read.');
  }
}

/// How far a coloured box goes down in the picture, for classes over
/// several rows. Null (not used) when the picture cannot be read, or does
/// not match where the text was found (a photo turned by the camera).
Future<CellEdge?> colourEdge(String imagePath, List<FoundText> pieces) async {
  try {
    final bytes = await File(imagePath).readAsBytes();
    final codec = await ui.instantiateImageCodec(bytes);
    final image = (await codec.getNextFrame()).image;
    final w = image.width, h = image.height;
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    image.dispose();
    if (data == null) return null;
    for (final p in pieces) {
      if (p.right > w + 4 || p.bottom > h + 4) return null;
    }
    (int, int, int) at(int x, int y) {
      final i = (y * w + x) * 4;
      return (data.getUint8(i), data.getUint8(i + 1), data.getUint8(i + 2));
    }

    int far((int, int, int) a, (int, int, int) b) =>
        (a.$1 - b.$1).abs() + (a.$2 - b.$2).abs() + (a.$3 - b.$3).abs();
    return (double x, double fromY, double toY) {
      final px = x.round();
      final top = fromY.round();
      if (px < 0 || px >= w || top < 0 || top >= h) return null;
      final colour = at(px, top);
      // A white or very pale cell says nothing: grid lines are not seen.
      if (colour.$1 > 235 && colour.$2 > 235 && colour.$3 > 235) return null;
      var y = top;
      var off = 0;
      final last = toY.round().clamp(0, h - 1);
      while (y < last) {
        y++;
        if (far(at(px, y), colour) > 60) {
          off++;
          // A gap or a grid line between two boxes: another colour.
          if (off >= 1) return (y - off).toDouble();
        } else {
          off = 0;
        }
      }
      return y.toDouble();
    };
  } catch (_) {
    return null;
  }
}
