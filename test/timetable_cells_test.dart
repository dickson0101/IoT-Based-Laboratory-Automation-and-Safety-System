import 'package:flutter_test/flutter_test.dart';
import 'package:lab_monitoring_system/logic/timetable_photo.dart';

// The second timetable (image 48): labels in the middle of each row.
List<FoundText> pieces() {
  final p = <FoundText>[];
  const cols = {
    'Mon': 90.0,
    'Tue': 206.0,
    'Wed': 322.0,
    'Thu': 437.0,
    'Fri': 553.0,
  };
  const zh = ['星期一', '星期二', '星期三', '星期四', '星期五'];
  const en = ['Mon.', 'Tues.', 'Wed.', 'Thurs.', 'Fri.'];
  var i = 0;
  for (final x in cols.values) {
    p
      ..add(FoundText(zh[i], x + 40, 20, x + 72, 29))
      ..add(FoundText(en[i], x + 44, 33, x + 68, 42));
    i++;
  }
  p.add(const FoundText(r'时间\科目', 10, 22, 50, 31));
  const centres = <double>[63, 117, 195, 273, 352, 410, 467, 545, 622, 700];
  for (var r = 0; r < centres.length; r++) {
    final c = centres[r];
    final a = (7 + r).toString().padLeft(2, '0');
    final b = (8 + r).toString().padLeft(2, '0');
    p
      ..add(FoundText('${a}00', 10, c - 17, 30, c - 9))
      ..add(FoundText('/', 10, c - 4, 13, c + 4))
      ..add(FoundText('${b}00', 10, c + 8, 30, c + 16));
  }
  const tops = <int, double>{
    1: 84,
    2: 162,
    3: 240,
    4: 318,
    6: 432,
    7: 510,
    8: 588,
    9: 666,
  };
  void cell(String day, int row, List<String> lines) {
    final x = cols[day]! + 2;
    final y = tops[row]! + 9;
    for (var k = 0; k < lines.length; k++) {
      final t = y + k * 10;
      p.add(FoundText(lines[k], x, t, x + 5.0 * lines[k].length, t + 9));
    }
  }

  for (final r in [1, 2, 3]) {
    cell('Mon', r, [
      'MMPU3333',
      'Msia M-eth & Cul S',
      'Tan Ming Zheng',
      'IEB205',
      '(14 Times)',
    ]);
    cell('Thu', r, [
      'BMPU3193',
      'FIS',
      'Tan Ming Zheng',
      'Auditorium 2A',
      '(14 Times)',
    ]);
    cell('Wed', r, [
      'BGEN1013',
      'Academic English',
      'Shalini A/P Radha Krishnan',
      'Main Auditorium 4A',
      r == 3 ? '(7 Times- Odd Week)' : '(14 Times)',
    ]);
  }
  cell('Fri', 2, [
    'BGEN1013',
    'Academic English',
    'Shalini A/P Radha Krishnan',
    'Lec. Hall 3F',
    '(7 Times- Odd Week)',
  ]);
  for (final r in [3, 4]) {
    cell('Fri', r, [
      'BAES2082',
      'Engineer & Society',
      'Ir.Tan Suh Yong',
      'R230-231',
      '(14 Times)',
    ]);
  }
  cell('Thu', 6, [
    'BAEM2283',
    'Engineering Math III',
    'Hui Seng Kheong',
    'R230-231',
    '(14 Times)',
  ]);
  for (final r in [6, 7]) {
    cell('Fri', r, [
      'BAEM2283',
      'Engineering Math III',
      'Hui Seng Kheong',
      'R228-229',
      '(14 Times)',
    ]);
  }
  for (final r in [8, 9]) {
    cell('Tue', r, [
      'BAPS2003',
      'BPS & EM',
      'Chan Bun Seng',
      'R228-229',
      '(14 Times)',
    ]);
    cell('Thu', r, [
      'BAPS2003',
      'BPS & EM',
      'Chan Bun Seng',
      'R228-229',
      '(14 Times)',
    ]);
  }
  return p;
}

const want = {
  'Monday|08:00|11:00|MMPU3333|',
  'Wednesday|08:00|10:00|BGEN1013|',
  'Wednesday|10:00|11:00|BGEN1013|odd',
  'Thursday|08:00|11:00|BMPU3193|',
  'Friday|09:00|10:00|BGEN1013|odd',
  'Friday|10:00|12:00|BAES2082|',
  'Thursday|13:00|14:00|BAEM2283|',
  'Friday|13:00|15:00|BAEM2283|',
  'Tuesday|15:00|17:00|BAPS2003|',
  'Thursday|15:00|17:00|BAPS2003|',
};

String key(List<String> r) => '${r[0]}|${r[1]}|${r[2]}|${r[6]}|${r[7]}';

void main() {
  test(
    'labels in the middle of a row, odd weeks: read without the AI',
    () async {
      // The AI's answer cannot be read: the program reads every cell itself.
      final found = await TimetablePhoto.read(pieces(), (_) async => 'sorry');
      expect(found.note, contains('read the cells itself'));
      expect({for (final r in found.rows) key(r)}, want);
      final english = found.rows.firstWhere((r) => r[6] == 'BGEN1013');
      expect(english[3], 'Academic English');
      expect(english[4], 'Shalini A/P Radha Krishnan');
    },
  );

  test("the AI reads each different cell once; days and times stay the program's", () async {
    String? asked;
    final found = await TimetablePhoto.read(pieces(), (prompt) async {
      asked = prompt;
      // Only the first text answered, its code read better.
      return '{"cells":[["T1","MMPU3333","Malaysian Ethnic and Culture","Tan Ming Zheng","","all"]]}';
    });
    // 22 cells, 9 different texts.
    expect(RegExp(r'^T\d+: ', multiLine: true).allMatches(asked!).length, 9);
    expect(found.note, isNull);
    expect({for (final r in found.rows) key(r)}, want);
    expect(
      found.rows.firstWhere((r) => r[6] == 'MMPU3333')[3],
      'Malaysian Ethnic and Culture',
    );
  });
}
