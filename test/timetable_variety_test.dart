import 'package:flutter_test/flutter_test.dart';
import 'package:lab_monitoring_system/logic/timetable_photo.dart';

// Many timetable layouts, made here as the phone would read them, through
// the program alone (the AI's answer is junk, so nothing comes from it):
// every class must come out on its day and hours. A layout that fails here
// would fail on a real photo too.

/// One class: day (0 = Monday), first and last hour, code, odd weeks.
typedef Cls = (int, int, int, String, bool);

const classes = <Cls>[
  (0, 8, 10, 'AAA1001', false),
  (1, 9, 12, 'BBB2002', true),
  (2, 13, 14, 'CCC3003', false),
  (4, 10, 12, 'DDD4004', false),
];

const _subjects = {
  'AAA1001': 'Embedded Systems',
  'BBB2002': 'Academic English',
  'CCC3003': 'Data Mining',
  'DDD4004': 'Software Process',
};

const _days = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday'];

String hh(int h) => h.toString().padLeft(2, '0');

Set<String> want() => {
  for (final (d, from, to, code, odd) in classes)
    '${_days[d]}|${hh(from)}:00|${hh(to)}:00|$code|${odd ? 'odd' : ''}',
};

List<String> cellLines(String code, bool odd, {String? time}) => [
  code,
  _subjects[code]!,
  'Dr. Lim Wei',
  ?time,
  'Room R230-231',
  odd ? '(7 Times- Odd Week)' : '(14 Times)',
];

String dayLabel(int d, String style) => switch (style) {
  'short' => const ['Mon.', 'Tues.', 'Wed.', 'Thurs.', 'Fri.'][d],
  'long' => _days[d],
  'malay' => const ['Isnin', 'Selasa', 'Rabu', 'Khamis', 'Jumaat'][d],
  _ => const ['星期一', '星期二', '星期三', '星期四', '星期五'][d],
};

/// Time labels for the row of hour [h]: one or more lines.
List<String> timeLabel(int h, String style) => switch (style) {
  'single' => ['${hh(h)}:00'],
  'range' => ['${hh(h)}00 / ${hh(h + 1)}00'],
  'two-line' => ['${hh(h)}00', '/', '${hh(h + 1)}00'],
  'ampm' => [h < 12 ? '${h}am' : (h == 12 ? '12pm' : '${h - 12}pm')],
  _ => throw ArgumentError(style),
};

/// A grid with days across the top.
(List<FoundText>, CellEdge?) across({
  required String days,
  required String labels,
  required bool middle,
  bool merged = false,
  int? missing,
  int? misread,
  bool timesInCells = false,
}) {
  final p = <FoundText>[];
  double col(int d) => 120.0 + d * 150;
  double rowTop(int h) => 60.0 + (h - 7) * 80;
  for (var d = 0; d < 5; d++) {
    if (days == 'zh+en') {
      p.add(FoundText(dayLabel(d, 'zh'), col(d) + 40, 8, col(d) + 80, 20));
      p.add(FoundText(dayLabel(d, 'short'), col(d) + 45, 24, col(d) + 75, 36));
    } else {
      p.add(FoundText(dayLabel(d, days), col(d) + 40, 24, col(d) + 90, 36));
    }
  }
  if (!timesInCells) {
    for (var h = 7; h <= 17; h++) {
      if (h == missing) continue;
      final lines = [...timeLabel(h, labels)];
      // The phone reads this row's start wrongly, as 10:00.
      if (h == misread) {
        lines[0] = lines[0].replaceFirst(RegExp(r'^\d\d'), '10');
      }
      final y0 = rowTop(h) + (middle ? 40 - lines.length * 7 : 2);
      for (final (k, t) in lines.indexed) {
        p.add(
          FoundText(t, 10, y0 + k * 14, 10 + 7.0 * t.length, y0 + k * 14 + 11),
        );
      }
    }
  }
  final boxes = <(double, double, double)>[]; // x, top, bottom of a box
  for (final (d, from, to, code, odd) in classes) {
    void block(int h, {String? time}) {
      final lines = cellLines(code, odd, time: time);
      for (final (k, t) in lines.indexed) {
        final y = rowTop(h) + 6 + k * 12;
        p.add(FoundText(t, col(d) + 4, y, col(d) + 4 + 6.0 * t.length, y + 10));
      }
    }

    if (timesInCells) {
      block(from, time: '${hh(from)}:00-${hh(to)}:00');
    } else if (merged) {
      block(from);
      boxes.add((col(d), rowTop(from), rowTop(to) - 4));
    } else {
      for (var h = from; h < to; h++) {
        block(h);
      }
    }
  }
  // The coloured boxes as the photo shows them.
  double? edge(double x, double fromY, double toY) {
    for (final (bx, top, bottom) in boxes) {
      if (x >= bx && x <= bx + 140 && fromY >= top && fromY <= bottom) {
        return bottom < toY ? bottom : toY;
      }
    }
    return null;
  }

  return (p, merged ? edge : null);
}

/// A grid with days down the side and hours across the top.
List<FoundText> down({required String days, required String labels}) {
  final p = <FoundText>[];
  double colLeft(int h) => 120.0 + (h - 7) * 130;
  double rowTop(int d) => 60.0 + d * 110;
  for (var d = 0; d < 5; d++) {
    final t = dayLabel(d, days == 'zh+en' ? 'short' : days);
    p.add(
      FoundText(t, 10, rowTop(d) + 40, 10 + 7.0 * t.length, rowTop(d) + 52),
    );
  }
  for (var h = 7; h <= 17; h++) {
    final lines = timeLabel(h, labels);
    for (final (k, t) in lines.indexed) {
      p.add(
        FoundText(
          t,
          colLeft(h) + 2,
          10 + k * 14,
          colLeft(h) + 2 + 7.0 * t.length,
          21 + k * 14,
        ),
      );
    }
  }
  for (final (d, from, to, code, odd) in classes) {
    for (var h = from; h < to; h++) {
      for (final (k, t) in cellLines(code, odd).indexed) {
        final y = rowTop(d) + 6 + k * 12;
        p.add(
          FoundText(
            t,
            colLeft(h) + 4,
            y,
            colLeft(h) + 4 + 5.0 * t.length.clamp(0, 22),
            y + 10,
          ),
        );
      }
    }
  }
  return p;
}

/// A list, one class a line, under day headings or with the day in it.
List<FoundText> list({required bool headings}) {
  final p = <FoundText>[];
  var y = 20.0;
  for (var d = 0; d < 5; d++) {
    final mine = [
      for (final c in classes)
        if (c.$1 == d) c,
    ];
    if (mine.isEmpty) continue;
    if (headings) {
      p.add(FoundText(_days[d], 10, y, 90, y + 12));
      y += 20;
    }
    for (final (_, from, to, code, odd) in mine) {
      final parts = [
        if (!headings) _days[d],
        '${hh(from)}:00 - ${hh(to)}:00',
        code,
        _subjects[code]!,
        'Dr. Lim Wei',
        if (odd) 'Odd weeks',
      ];
      var x = 10.0;
      for (final t in parts) {
        p.add(FoundText(t, x, y, x + 7.0 * t.length, y + 12));
        x += 7.0 * t.length + 20;
      }
      y += 20;
    }
  }
  return p;
}

Future<Set<String>> readIt(List<FoundText> pieces, {CellEdge? edge}) async {
  final found = await TimetablePhoto.read(
    pieces,
    (_) async => 'no',
    edge: edge,
  );
  return {
    for (final r in found.rows) '${r[0]}|${r[1]}|${r[2]}|${r[6]}|${r[7]}',
  };
}

void main() {
  group('Grids with days across the top', () {
    for (final days in ['short', 'long', 'zh+en', 'malay']) {
      for (final labels in ['single', 'range', 'two-line', 'ampm']) {
        for (final middle in [false, true]) {
          test(
            '$days days, $labels labels, ${middle ? 'middle' : 'top'}',
            () async {
              final (p, _) = across(days: days, labels: labels, middle: middle);
              expect(await readIt(p), want());
            },
          );
        }
      }
    }
  });

  group('Labels the phone missed', () {
    for (final labels in ['single', 'range', 'two-line']) {
      for (final missing in [9, 10, 11]) {
        test('$labels, the $missing:00 label missing', () async {
          final (p, _) = across(
            days: 'short',
            labels: labels,
            middle: false,
            missing: missing,
          );
          expect(await readIt(p), want());
        });
      }
    }
  });

  group('A label read as an earlier time (1600 as 1000)', () {
    for (final labels in ['single', 'two-line', 'range']) {
      for (final middle in [false, true]) {
        test('$labels labels, ${middle ? 'middle' : 'top'}', () async {
          final (p, _) = across(
            days: 'zh+en',
            labels: labels,
            middle: middle,
            misread: 16,
          );
          expect(await readIt(p), want());
        });
      }
    }
  });

  group('A class over several rows in one coloured box', () {
    for (final labels in ['single', 'two-line']) {
      for (final middle in [false, true]) {
        test('$labels labels, ${middle ? 'middle' : 'top'}', () async {
          final (p, edge) = across(
            days: 'zh+en',
            labels: labels,
            middle: middle,
            merged: true,
          );
          expect(await readIt(p, edge: edge), want());
        });
      }
    }
  });

  test('times written in the cells, no time labels', () async {
    final (p, _) = across(
      days: 'short',
      labels: 'single',
      middle: false,
      timesInCells: true,
    );
    expect(await readIt(p), want());
  });

  group('Grids with days down the side', () {
    for (final labels in ['single', 'range', 'two-line']) {
      test('$labels labels across the top', () async {
        expect(await readIt(down(days: 'long', labels: labels)), want());
      });
    }
  });

  group('Lists', () {
    test('the day on every line', () async {
      expect(await readIt(list(headings: false)), want());
    });
    test('under day headings', () async {
      expect(await readIt(list(headings: true)), want());
    });
  });

  group('Times written in a class', () {
    test('ranges in many forms; codes and rooms are not times', () {
      expect(TimetablePhoto.rangeIn('8:00-10:00'), (480, 600));
      expect(TimetablePhoto.rangeIn('0800 - 1000'), (480, 600));
      expect(TimetablePhoto.rangeIn('2pm to 4pm'), (840, 960));
      expect(TimetablePhoto.rangeIn('1 - 3pm'), (780, 900));
      expect(TimetablePhoto.rangeIn('Room R230-231'), isNull);
      expect(TimetablePhoto.rangeIn('EEE3013'), isNull);
      expect(TimetablePhoto.rangeIn('Week 1-14'), isNull);
    });
  });

  group('Things to check on the review screen', () {
    test('two classes at once, too short, too long, no code', () {
      final w = TimetablePhoto.warnings([
        ['Monday', '08:00', '10:00', 'A', '', '', 'AAA1001', ''],
        ['Monday', '09:00', '11:00', 'B', '', '', 'BBB2002', ''],
        ['Tuesday', '09:00', '09:15', 'C', '', '', 'CCC3003', ''],
        ['Wednesday', '08:00', '15:00', 'D', '', '', 'DDD4004', ''],
        ['Thursday', '08:00', '09:00', 'E', '', '', '', ''],
        // Odd and even weeks do not clash.
        ['Friday', '08:00', '09:00', 'F', '', '', 'FFF1', 'odd'],
        ['Friday', '08:00', '09:00', 'G', '', '', 'GGG1', 'even'],
      ]);
      expect(w[0], contains('same time as BBB2002'));
      expect(w[1], contains('same time as AAA1001'));
      expect(w[2], contains('Very short'));
      expect(w[3], contains('Over 6 hours'));
      expect(w[4], 'No course code found.');
      expect(w[5], isNull);
      expect(w[6], isNull);
    });
  });
}
