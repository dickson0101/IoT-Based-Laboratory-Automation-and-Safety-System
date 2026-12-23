import 'package:flutter_test/flutter_test.dart';
import 'package:lab_monitoring_system/logic/timetable_photo.dart';

// A real university timetable (days across, "0800", "/", "0900" on three
// lines down the side, five lines a cell), as the phone reads it.
List<FoundText> pieces() {
  final p = <FoundText>[
    const FoundText('时间表 Timetable B3008 学生: B250052A', 180, 35, 806, 53),
    const FoundText(r'时间\科目', 20, 108, 110, 122),
  ];
  const cols = {'Mon': 127.0, 'Tue': 285.0, 'Wed': 444.0, 'Thu': 603.0};
  const zh = ['星期一', '星期二', '星期三', '星期四'];
  const en = ['Mon.', 'Tues.', 'Wed.', 'Thurs.'];
  var i = 0;
  for (final x in cols.values) {
    p
      ..add(FoundText(zh[i], x + 50, 100, x + 100, 114))
      ..add(FoundText(en[i], x + 55, 118, x + 92, 129));
    i++;
  }
  // Rows: top of each row, and its start and end labels.
  const rowTop = <double>[143, 224, 334, 443, 553, 635, 717, 826, 935, 1017];
  for (var r = 0; r < rowTop.length; r++) {
    final y = rowTop[r];
    final a = (7 + r).toString().padLeft(2, '0');
    final b = (8 + r).toString().padLeft(2, '0');
    p
      ..add(FoundText('${a}00', 17, y, 48, y + 11))
      ..add(FoundText('/', 17, y + 15, 22, y + 26))
      ..add(FoundText('${b}00', 17, y + 30, 48, y + 41));
  }
  void cell(String day, int row, List<String> lines) {
    final x = cols[day]! + 1;
    final y = rowTop[row] - 2;
    for (var k = 0; k < lines.length; k++) {
      final top = y + k * 15;
      p.add(FoundText(lines[k], x, top, x + 6.5 * lines[k].length, top + 12));
    }
  }

  for (final r in [1, 2, 3]) {
    cell('Mon', r, [
      'AMPU3263',
      'Kepimpinan',
      'Lee Shiau Yun',
      'Auditorium 2A',
      '(14 Times)',
    ]);
    cell('Tue', r, [
      'CMPU3323',
      'Intro to Buddhism',
      'Fu Yek Ming',
      'Main Auditorium 4A',
      '(14 Times)',
    ]);
  }
  for (final r in [2, 3, 4]) {
    cell('Wed', r, [
      'BTSE2153',
      'Soft Evo & Main',
      'Ang Jun Chin',
      'Lec. Hall 3F',
      '(14 Times)',
    ]);
  }
  for (final r in [6, 7]) {
    cell('Tue', r, [
      'BTIS3204',
      'F. Year Project II',
      'Nur Shamilla Binti Selamat',
      'Comp. Lab 115A',
      '(14 Times)',
    ]);
  }
  for (final r in [6, 7, 8]) {
    cell('Thu', r, [
      'BTSE2043',
      'Software Process',
      'Noor Fatihah Bt Mazlam',
      r == 8 ? 'Lecture Hall 2F' : 'Lec. Hall 3F',
      '(14 Times)',
    ]);
  }
  return p;
}

void main() {
  test('every cell lands on its day and hour, its lines as one piece', () {
    final layout = TimetablePhoto.describeLayout(pieces());
    final placed = [
      for (final line in layout.split('\n'))
        if (RegExp(r'\[(\w+), ([\d:]+-[\d:]+)\]$').firstMatch(line)
            case final m?)
          '${line.split(' ')[2]} ${m[1]} ${m[2]}',
    ];
    expect(placed, hasLength(14));
    expect(placed, contains('AMPU3263 Mon 08:00-09:00'));
    expect(placed, contains('AMPU3263 Mon 10:00-11:00'));
    expect(placed, contains('BTSE2153 Wed 11:00-12:00'));
    expect(placed, contains('BTIS3204 Tue 14:00-15:00'));
    expect(placed, contains('BTSE2043 Thu 15:00-16:00'));
    // Each cell is one line: code, subject, lecturer, room together.
    expect(
      layout,
      contains(
        'AMPU3263 / Kepimpinan / Lee Shiau Yun / Auditorium 2A / (14 Times) '
        '[Mon, 08:00-09:00]',
      ),
    );
  });

  test('a row whose start label the phone missed still starts on time', () {
    // The "0900" at the top of the 09:00 row is not read; the "0900" at the
    // bottom of the row above still says when it begins.
    final missing = [
      for (final p in pieces())
        if (!(p.text == '0900' && p.top == 334)) p,
    ];
    final layout = TimetablePhoto.describeLayout(missing);
    expect(layout, contains('BTSE2153 / Soft Evo & Main'));
    expect(layout, contains('[Wed, 09:00-10:00]'));
    expect(layout, isNot(contains('[Wed, 08:00')));
    expect(layout, contains('[Mon, 09:00-10:00]'));
  });

  test('day labels in Chinese, English or Malay', () {
    expect(TimetablePhoto.dayOf('星期四'), 'Thu');
    expect(TimetablePhoto.dayOf('Thurs.'), 'Thu');
    expect(TimetablePhoto.dayOf('Khamis'), 'Thu');
    expect(TimetablePhoto.dayOf('Software Process'), isNull);
  });
}
