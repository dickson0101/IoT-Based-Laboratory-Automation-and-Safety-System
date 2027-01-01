import '../models/lab_records.dart';
import 'json_answer.dart';

/// A closed day read from somewhere, before the administrator picks it.
class HolidayDraft {
  HolidayDraft({
    required this.name,
    required this.from,
    required this.to,
    this.note = '',
    this.states = const [],
    this.picked = true,
  });

  final String name;

  /// "2026-12-25", both days included.
  final String from;
  final String to;

  /// "Public holiday in Selangor", "Date may change", or "".
  final String note;

  /// Empty: for the whole country.
  final List<String> states;
  bool picked;
}

/// Reading closed days: Google's public holiday calendar, a CSV or Excel
/// sheet, or the text of a photo (through Groq).
class HolidayImport {
  HolidayImport._();

  /// Google's public calendar of Malaysian holidays (no key, no sign-in).
  static const googleMalaysia =
      'https://calendar.google.com/calendar/ical/'
      'en.malaysia%23holiday%40group.v.calendar.google.com/public/basic.ics';

  /// States and territories as Google names them.
  static const states = [
    'Johor',
    'Kedah',
    'Kelantan',
    'Kuala Lumpur',
    'Labuan',
    'Malacca',
    'Negeri Sembilan',
    'Pahang',
    'Penang',
    'Perak',
    'Perlis',
    'Putrajaya',
    'Sabah',
    'Sarawak',
    'Selangor',
    'Terengganu',
  ];

  /// The holidays in a calendar (.ics) file. National public holidays are
  /// picked; a state's are picked when [state] is one of them; observances
  /// (Valentine's Day and so on) are left out.
  static List<HolidayDraft> fromIcs(String ics, {String? state}) {
    // Long lines continue on the next line after one space.
    final lines = ics
        .replaceAll('\r\n', '\n')
        .replaceAll('\n ', '')
        .split('\n');
    final out = <HolidayDraft>[];
    Map<String, String>? event;
    for (final line in lines) {
      if (line == 'BEGIN:VEVENT') {
        event = {};
      } else if (line == 'END:VEVENT') {
        final e = event;
        event = null;
        if (e == null) continue;
        final from = _icsDate(e['DTSTART']);
        final end = _icsDate(e['DTEND']);
        final summary = _unescape(e['SUMMARY'] ?? '').trim();
        final name = _short(summary.replaceAll(_googleExtra, '').trim());
        if (from == null || name.isEmpty) continue;
        // DTEND is the day after the last one.
        final to = end == null ? from : _dayBefore(end);
        final description = _unescape(e['DESCRIPTION'] ?? '');
        if (description.startsWith('Observance')) continue;
        final firstLine = description.split('\n').first.trim();
        final places = firstLine.startsWith('Public holiday in ')
            ? firstLine
                  .substring('Public holiday in '.length)
                  .split(',')
                  .map((s) => s.trim())
                  .where((s) => s.isNotEmpty)
                  .toList()
            : const <String>[];
        final tentative =
            description.contains('tentative') ||
            summary.contains('(tentative)');
        out.add(
          HolidayDraft(
            name: name,
            from: from,
            to: to.compareTo(from) < 0 ? from : to,
            states: places,
            note: [
              if (places.isNotEmpty) 'Only in ${places.join(', ')}',
              if (tentative) 'Date may change',
            ].join(' · '),
            picked: places.isEmpty || (state != null && places.contains(state)),
          ),
        );
      } else if (event != null) {
        final colon = line.indexOf(':');
        if (colon <= 0) continue;
        // "DTSTART;VALUE=DATE:20261225" -> DTSTART
        final key = line.substring(0, colon).split(';').first;
        event[key] = line.substring(colon + 1);
      }
    }
    out.sort((a, b) => a.from.compareTo(b.from));
    return out;
  }

  /// What Google adds after a name. The note under it says the same, and with
  /// it many names are too long to save.
  static final _googleExtra = RegExp(r'\s*\((regional holiday|tentative)\)');

  /// Never longer than can be saved.
  static String _short(String name) => name.length > Holiday.maxName
      ? name.substring(0, Holiday.maxName).trim()
      : name;

  static String? _icsDate(String? v) {
    final m = RegExp(r'^(\d{4})(\d{2})(\d{2})').firstMatch(v ?? '');
    return m == null ? null : '${m[1]}-${m[2]}-${m[3]}';
  }

  static String _dayBefore(String key) {
    final d = DateTime.parse('${key}T00:00:00Z')
        .subtract(const Duration(days: 1));
    return _key(d);
  }

  static String _key(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  static String _unescape(String s) => s
      .replaceAll(r'\n', '\n')
      .replaceAll(r'\,', ',')
      .replaceAll(r'\;', ';')
      .replaceAll(r'\\', r'\');

  static const header = 'name,from,to';

  /// A CSV to fill in: the last day may be left empty for one day.
  static String template() =>
      '$header\n'
      'Christmas,2026-12-25,\n'
      'Semester break,2027-01-18,2027-01-24\n';

  static List<List<String>> templateRows() => [
    ['Christmas', '2026-12-25', ''],
    ['Semester break', '2027-01-18', '2027-01-24'],
  ];

  static const _months = {
    'jan': 1, 'feb': 2, 'mar': 3, 'apr': 4, 'may': 5, 'jun': 6, //
    'jul': 7, 'aug': 8, 'sep': 9, 'oct': 10, 'nov': 11, 'dec': 12,
  };

  /// "2026-12-25", "25/12/2026", "25-12-2026", "25 Dec 2026", "Dec 25,
  /// 2026", or an Excel date ("2026-12-25 00:00:00.000"); null otherwise.
  static String? parseDate(String text) {
    final t = text.trim().toLowerCase();
    if (t.isEmpty) return null;
    DateTime? d;
    var m = RegExp(r'^(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})').firstMatch(t);
    if (m != null) {
      d = _safe(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
    }
    if (d == null) {
      final n = RegExp(r'^(\d{1,2})[-/.](\d{1,2})[-/.](\d{4})$').firstMatch(t);
      if (n != null) {
        d = _safe(int.parse(n[3]!), int.parse(n[2]!), int.parse(n[1]!));
      }
    }
    if (d == null) {
      final n = RegExp(r'^(\d{1,2})\s+([a-z]{3})[a-z]*\.?,?\s+(\d{4})$')
          .firstMatch(t);
      if (n != null && _months[n[2]] != null) {
        d = _safe(int.parse(n[3]!), _months[n[2]]!, int.parse(n[1]!));
      }
    }
    if (d == null) {
      final n = RegExp(r'^([a-z]{3})[a-z]*\.?\s+(\d{1,2}),?\s+(\d{4})$')
          .firstMatch(t);
      if (n != null && _months[n[1]] != null) {
        d = _safe(int.parse(n[3]!), _months[n[1]]!, int.parse(n[2]!));
      }
    }
    return d == null ? null : _key(d);
  }

  static DateTime? _safe(int y, int m, int d) {
    if (m < 1 || m > 12 || d < 1 || d > 31 || y < 2000 || y > 2100) return null;
    final date = DateTime.utc(y, m, d);
    return date.month == m ? date : null;
  }

  /// Rows of a CSV or Excel sheet: name, first day, last day (may be
  /// empty). A first row of headings is skipped. Returns what was read and
  /// what could not be.
  static (List<HolidayDraft>, List<String>) fromTable(
    List<List<String>> table,
  ) {
    final out = <HolidayDraft>[];
    final problems = <String>[];
    for (final (i, row) in table.indexed) {
      final cells = [for (final c in row) c.trim()];
      if (cells.every((c) => c.isEmpty)) continue;
      if (i == 0 && cells.first.toLowerCase() == 'name') continue;
      final name = cells.isNotEmpty ? cells[0] : '';
      final from = cells.length > 1 ? parseDate(cells[1]) : null;
      final to = cells.length > 2 && cells[2].isNotEmpty
          ? parseDate(cells[2])
          : from;
      if (name.isEmpty || from == null || to == null) {
        problems.add('Row ${i + 1}: needs a name and a date like 2026-12-25.');
        continue;
      }
      if (to.compareTo(from) < 0) {
        problems.add('Row ${i + 1}: the last day is before the first.');
        continue;
      }
      out.add(HolidayDraft(name: _short(name), from: from, to: to));
    }
    return (out, problems);
  }

  /// What Groq is asked about the text of a photo of a holiday list or a
  /// calendar.
  static String prompt(String text, {required int year}) =>
      '''
The text below was read from a photo of a list of public holidays or a
calendar of closed days. Each line is "x,y: text" with the position on the
photo. List every holiday or closed day in it.

Answer with JSON only:
{"holidays":[{"name":"Christmas","from":"2026-12-25","to":"2026-12-25"}]}
- from and to are the first and the last day, as YYYY-MM-DD. If the photo
  gives no year, use $year.
- Copy names as printed. Leave out anything that is not a day off.

Text:
$text
''';

  /// The holidays in Groq's answer.
  static List<HolidayDraft> parseAnswer(String answer) {
    final json = jsonInAnswer(answer);
    final list = json is Map ? json['holidays'] : null;
    if (list is! List) throw const FormatException('No holidays');
    final (drafts, _) = fromTable([
      for (final h in list)
        if (h is Map)
          ['${h['name'] ?? ''}', '${h['from'] ?? ''}', '${h['to'] ?? ''}'],
    ]);
    return drafts;
  }
}
