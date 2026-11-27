import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

import '../logic/timetable_photo.dart';
import 'groq_client.dart';

/// Reads a timetable photo: the phone finds the text (ML Kit, offline, no
/// limit), then Groq arranges that text into classes. Only text leaves the
/// phone, never the picture.
Future<PhotoTimetable> readTimetablePhoto(
  String imagePath, {
  GroqClient? groq,
}) async {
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
  final layout = TimetablePhoto.describeLayout(pieces);
  final answer = await (groq ?? GroqClient()).askForJson(
    TimetablePhoto.prompt(layout),
  );
  try {
    return TimetablePhoto.parseAnswer(answer);
  } on FormatException {
    throw const GroqException('Groq answered in a way the app cannot read.');
  }
}
