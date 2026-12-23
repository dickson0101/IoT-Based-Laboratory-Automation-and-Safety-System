import '../models/lab_models.dart';

/// Reading and writing the weekly timetable as a CSV file.
///
/// One row per class, with a header row:
///
///     day,start,end,subject,lecturer,group,enrolled,code,weeks
///     Monday,09:00,11:00,Embedded Systems,Dr. Irene,ES-3A,30,EEE3013,all
///
/// Day can be a name (Monday, Mon) or a number (1 = Monday ... 7 = Sunday).
/// Times can be 24-hour (14:30) or 12-hour (2:30 PM). Group and enrolled may
/// be left empty, and so can code (the course code) and weeks (all, odd or
/// even: the weeks of the semester the class is held in), the last two
/// columns, which older files do not have. A spreadsheet saved as "CSV
/// (Comma delimited)" works as is.
class TimetableCsv {
  const TimetableCsv._();

  static const header =
      'day,start,end,subject,lecturer,group,enrolled,code,weeks';

  static const _dayNames = [
    'monday',
    'tuesday',
    'wednesday',
    'thursday',
    'friday',
    'saturday',
    'sunday',
  ];

  /// A two-row example to start a new file from.
  static String template() =>
      '$header\n'
      'Monday,09:00,11:00,Embedded Systems,Dr. Irene,ES-3A,30,EEE3013,all\n'
      'Wednesday,14:00,17:00,Computer Networks Lab,Mr. Faizal,CN-2C,24,'
      'EEE2024,odd\n'
      'Wednesday,14:00,17:00,Signals Lab,Ms. Tan,SG-2A,24,EEE2031,even\n';

  /// The whole week as rows of cells (no header), Monday first, each day in
  /// start-time order: for CSV and Excel alike.
  static List<List<String>> rows(Map<int, List<ScheduleEntry>> schedule) => [
    for (var day = 0; day < 7; day++)
      for (final e
          in [...?schedule[day]]..sort(
            (a, b) =>
                minutesOf(a.startTime)!.compareTo(minutesOf(b.startTime)!),
          ))
        [
          _capitalise(_dayNames[day]),
          _clock24(e.startTime),
          _clock24(e.endTime),
          e.subject,
          e.lecturer,
          e.group ?? '',
          e.enrolled?.toString() ?? '',
          e.code ?? '',
          e.weeks.code,
        ],
  ];

  /// The template's rows (no header), for an Excel template.
  static List<List<String>> templateRows() => [
    for (final line in template().trim().split('\n').skip(1)) line.split(','),
  ];

  /// The whole week as CSV, Monday first, each day in start-time order.
  static String export(Map<int, List<ScheduleEntry>> schedule) => [
    header,
    for (final r in rows(schedule)) r.map(_quote).join(','),
    '',
  ].join('\n');

  /// Cells read from an Excel sheet (or any table) as CSV text, so it is
  /// checked exactly like a CSV file.
  static String fromTable(List<List<String>> table) => [
    for (final r in table)
      if (r.any((c) => c.trim().isNotEmpty)) r.map(_quote).join(','),
  ].join('\n');

  /// Reads a CSV file. Rows that cannot be read are skipped and listed in
  /// [TimetableImport.problems] with their line number, so one typo does not
  /// throw away the whole file.
  static TimetableImport parse(String text, {required String room}) {
    final schedule = <int, List<ScheduleEntry>>{};
    final problems = <String>[];
    final lines = text
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .split('\n');
    var count = 0;

    for (var i = 0; i < lines.length; i++) {
      final line = lines[i].trim();
      final lineNo = i + 1;
      if (line.isEmpty) continue;
      final cells = _splitRow(line).map((c) => c.trim()).toList();
      // A header row is recognised by its first cell, wherever it appears.
      if (cells.first.toLowerCase().replaceAll('﻿', '') == 'day') continue;

      if (cells.length < 5) {
        problems.add(
          'Line $lineNo: needs at least day, start, end, subject and '
          'lecturer.',
        );
        continue;
      }
      final day = dayIndex(cells[0]);
      final start = minutesOf(cells[1]);
      final end = minutesOf(cells[2]);
      if (day == null) {
        problems.add('Line $lineNo: "${cells[0]}" is not a day.');
        continue;
      }
      if (start == null || end == null) {
        problems.add(
          'Line $lineNo: times must look like 09:00, 14:30 or 2:30 PM.',
        );
        continue;
      }
      if (end <= start) {
        problems.add('Line $lineNo: the class must end after it starts.');
        continue;
      }
      if (cells[3].isEmpty) {
        problems.add('Line $lineNo: the subject is empty.');
        continue;
      }
      final enrolledText = cells.length > 6 ? cells[6] : '';
      final enrolled = enrolledText.isEmpty ? null : int.tryParse(enrolledText);
      if (enrolledText.isNotEmpty && enrolled == null) {
        problems.add('Line $lineNo: enrolled must be a whole number.');
        continue;
      }

      count++;
      (schedule[day] ??= []).add(
        ScheduleEntry(
          id: 'sch-import-${DateTime.now().microsecondsSinceEpoch}-$count',
          subject: cells[3],
          startTime: clock12(start),
          endTime: clock12(end),
          lecturer: cells[4],
          room: room,
          group: cells.length > 5 && cells[5].isNotEmpty ? cells[5] : null,
          enrolled: enrolled,
          code: cells.length > 7 && cells[7].isNotEmpty
              ? cells[7].toUpperCase()
              : null,
          weeks: WeekPattern.parse(cells.length > 8 ? cells[8] : null),
        ),
      );
    }
    for (final list in schedule.values) {
      list.sort(
        (a, b) => minutesOf(a.startTime)!.compareTo(minutesOf(b.startTime)!),
      );
    }
    return TimetableImport(schedule, problems, count);
  }

  /// 0 for Monday ... 6 for Sunday, from a name, a short name or 1-7.
  static int? dayIndex(String text) {
    final t = text.trim().toLowerCase();
    final number = int.tryParse(t);
    if (number != null) return number >= 1 && number <= 7 ? number - 1 : null;
    if (t.length < 3) return null;
    for (var i = 0; i < _dayNames.length; i++) {
      if (_dayNames[i].startsWith(t)) return i;
    }
    return null;
  }

  /// Minutes after midnight from "9:00", "09:00", "14:30" or "2:30 PM".
  static int? minutesOf(String text) {
    final match = RegExp(
      r'^(\d{1,2})[:.](\d{2})(?::\d{2})?\s*([ap]\.?m\.?)?$',
      caseSensitive: false,
    ).firstMatch(text.trim());
    if (match == null) return null;
    var hour = int.parse(match.group(1)!);
    final minute = int.parse(match.group(2)!);
    final suffix = match.group(3)?.toLowerCase().replaceAll('.', '');
    if (minute > 59) return null;
    if (suffix != null) {
      if (hour < 1 || hour > 12) return null;
      if (suffix == 'am' && hour == 12) hour = 0;
      if (suffix == 'pm' && hour != 12) hour += 12;
    } else if (hour > 23) {
      return null;
    }
    return hour * 60 + minute;
  }

  /// "2:30 PM", the form the rest of the app shows.
  static String clock12(int minutes) {
    final hour = minutes ~/ 60;
    final minute = (minutes % 60).toString().padLeft(2, '0');
    final hour12 = hour % 12 == 0 ? 12 : hour % 12;
    return '$hour12:$minute ${hour < 12 ? 'AM' : 'PM'}';
  }

  static String _clock24(String text) {
    final minutes = minutesOf(text) ?? 0;
    return '${(minutes ~/ 60).toString().padLeft(2, '0')}:'
        '${(minutes % 60).toString().padLeft(2, '0')}';
  }

  static String _capitalise(String s) => s[0].toUpperCase() + s.substring(1);

  /// Quotes a cell that contains a comma or a quote, as spreadsheets do.
  /// The header and [rows] as CSV text, for checking rows built in the app
  /// (from a photo) exactly as a file would be checked.
  /// [rows] are day, start, end, subject, lecturer, group and, optionally,
  /// code and weeks (no enrolled number: a photo does not show it).
  static String fromRows(List<List<String>> rows) => [
    header,
    for (final row in rows)
      [
        ...row.take(6),
        '',
        if (row.length > 6) row[6] else '',
        if (row.length > 7) row[7] else '',
      ].map(_quote).join(','),
  ].join('\n');

  static String _quote(String cell) => cell.contains(',') || cell.contains('"')
      ? '"${cell.replaceAll('"', '""')}"'
      : cell;

  /// Splits one CSV row, honouring "quoted, cells" and "" escapes.
  static List<String> _splitRow(String line) {
    final cells = <String>[];
    final current = StringBuffer();
    var quoted = false;
    for (var i = 0; i < line.length; i++) {
      final c = line[i];
      if (quoted) {
        if (c == '"' && i + 1 < line.length && line[i + 1] == '"') {
          current.write('"');
          i++;
        } else if (c == '"') {
          quoted = false;
        } else {
          current.write(c);
        }
      } else if (c == '"') {
        quoted = true;
      } else if (c == ',') {
        cells.add(current.toString());
        current.clear();
      } else {
        current.write(c);
      }
    }
    cells.add(current.toString());
    return cells;
  }
}

/// What a CSV file held: the classes by weekday, and the rows skipped.
class TimetableImport {
  const TimetableImport(this.schedule, this.problems, this.count);

  final Map<int, List<ScheduleEntry>> schedule;
  final List<String> problems;

  /// How many classes were read.
  final int count;
}
