import 'dart:convert';

/// A piece of text read from a timetable photo, and where it was.
class FoundText {
  const FoundText(this.text, this.left, this.top, this.right, this.bottom);

  final String text;
  final double left, top, right, bottom;
}

/// The classes read from a photo, as rows: day, start, end, subject,
/// lecturer, group, code; plus anything the reader was unsure of.
class PhotoTimetable {
  const PhotoTimetable(this.rows, this.note);

  final List<List<String>> rows;

  /// Null when the reader had nothing to add.
  final String? note;
}

/// Turning a photo's text into a timetable. The phone reads the text; a
/// language model only arranges it, so it never sees the picture itself.
class TimetablePhoto {
  const TimetablePhoto._();

  /// The text with its position, one piece a line, top to bottom and left to
  /// right. Positions are scaled to 0-1000 across the text found, so pieces
  /// in one column share an x range and pieces in one row a y range: that is
  /// how a class is matched to its day and its times.
  static String describeLayout(List<FoundText> pieces) {
    final found = [
      for (final p in pieces)
        if (p.text.trim().isNotEmpty) p,
    ];
    if (found.isEmpty) return '';
    var minX = found.first.left, maxX = found.first.right;
    var minY = found.first.top, maxY = found.first.bottom;
    for (final p in found) {
      if (p.left < minX) minX = p.left;
      if (p.right > maxX) maxX = p.right;
      if (p.top < minY) minY = p.top;
      if (p.bottom > maxY) maxY = p.bottom;
    }
    final width = maxX - minX <= 0 ? 1.0 : maxX - minX;
    final height = maxY - minY <= 0 ? 1.0 : maxY - minY;
    int sx(double x) => ((x - minX) / width * 1000).round();
    int sy(double y) => ((y - minY) / height * 1000).round();

    final sorted = [...found]
      ..sort((a, b) {
        final row = sy(a.top).compareTo(sy(b.top));
        return row != 0 ? row : sx(a.left).compareTo(sx(b.left));
      });
    return [
      for (final p in sorted)
        '[x ${sx(p.left)}-${sx(p.right)}, y ${sy(p.top)}-${sy(p.bottom)}] '
            '${p.text.trim()}',
    ].join('\n');
  }

  /// What the language model is asked. The answer must be JSON only.
  static String prompt(String layout) => '''
You read a university laboratory's weekly timetable. Below is the text found in a photo of it, one piece per line, each with its position: x from 0 (left) to 1000 (right) and y from 0 (top) to 1000 (bottom).

Work out every class. A timetable is usually a grid: days down one side and times across the top, or the other way round.
- Day: the day label whose row (or column) the class sits in.
- Times: compare the class text's x range (or y range) with the time labels. Each time label marks the start of a slot that lasts until the next label; the last slot is as long as the one before it. A class starts at the first slot its range overlaps and ends at the end of the last slot it overlaps. Example: labels 09:00, 10:00, 11:00, 12:00 and a class reaching into the 12:00 slot ends at 13:00.
- Lines directly below a class with a similar x range (lecturer, group, room) belong to that class.

Answer with JSON only, in exactly this form:
{"classes":[{"day":"Monday","start":"09:00","end":"11:00","code":"EEE3013","subject":"Embedded Systems","lecturer":"Dr. Irene","group":"ES-3A"}],"note":""}

Rules:
- day is the full English day name.
- code is the course code (letters and digits like EEE3013) when shown, else "". Keep it out of subject.
- start and end are 24-hour HH:MM.
- lecturer and group are "" when the timetable does not show them. Never invent a name.
- Leave out anything that is not a class (titles, breaks, lunch, legends).
- note says briefly in English what you were unsure of, or is "".

Text found:
$layout''';

  /// The model's answer as rows. Missing fields become empty cells, which
  /// the CSV check then reports, so nothing is silently dropped.
  static PhotoTimetable parseAnswer(String answer) {
    final start = answer.indexOf('{');
    final end = answer.lastIndexOf('}');
    if (start < 0 || end <= start) {
      throw const FormatException('The answer had no JSON in it.');
    }
    final json = jsonDecode(answer.substring(start, end + 1));
    if (json is! Map) {
      throw const FormatException('The answer was not a JSON object.');
    }
    String cell(Object? v) => v == null ? '' : '$v'.trim();
    final classes = json['classes'];
    final rows = <List<String>>[
      if (classes is List)
        for (final c in classes)
          if (c is Map)
            [
              cell(c['day']),
              cell(c['start']),
              cell(c['end']),
              cell(c['subject']),
              cell(c['lecturer']),
              cell(c['group']),
              cell(c['code']).toUpperCase(),
            ],
    ];
    final note = cell(json['note']);
    return PhotoTimetable(rows, note.isEmpty ? null : note);
  }
}
