import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lab_monitoring_system/logic/lab_time.dart';
import 'package:lab_monitoring_system/logic/timetable_csv.dart';
import 'package:lab_monitoring_system/models/lab_models.dart';
import 'package:lab_monitoring_system/models/lab_records.dart';
import 'package:lab_monitoring_system/models/semester.dart';

import 'support/example_lab.dart';

void main() {
  group('Odd and even weeks', () {
    test('words a timetable prints are read', () {
      expect(WeekPattern.parse('Odd week'), WeekPattern.odd);
      expect(WeekPattern.parse('genap'), WeekPattern.even);
      expect(WeekPattern.parse('单周'), WeekPattern.odd);
      expect(WeekPattern.parse(''), WeekPattern.every);
      expect(WeekPattern.odd.holdsIn(1), isTrue);
      expect(WeekPattern.odd.holdsIn(2), isFalse);
      expect(WeekPattern.even.holdsIn(2), isTrue);
    });

    test('weeks count from the Monday of the week the semester starts', () {
      // Wednesday 2 September 2026: its week is week 1.
      const sem = Semester(
        id: 's1',
        name: 'Semester 1',
        from: '2026-09-02',
        to: '2026-12-20',
      );
      expect(sem.weekOf(DateTime(2026, 8, 31)), 1);
      expect(sem.weekOf(DateTime(2026, 9, 6)), 1);
      expect(sem.weekOf(DateTime(2026, 9, 7)), 2);
      const odd = ScheduleEntry(
        id: 'a',
        subject: 'Lab',
        startTime: '9:00 AM',
        endTime: '10:00 AM',
        lecturer: 'X',
        room: 'B-03',
        weeks: WeekPattern.odd,
      );
      expect(sem.holds(odd, DateTime(2026, 9, 2)), isTrue);
      expect(sem.holds(odd, DateTime(2026, 9, 9)), isFalse);
      expect(sem.holds(odd, DateTime(2026, 9, 16)), isTrue);
    });

    test('the CSV keeps the weeks column both ways', () {
      final result = TimetableCsv.parse(
        '${TimetableCsv.header}\n'
        'Monday,09:00,11:00,Robotics,Dr A,,,,odd\n'
        'Tuesday,09:00:00,10:00:00,Physics,Dr B,,,,even\n',
        room: 'B-03',
      );
      expect(result.problems, isEmpty);
      expect(result.schedule[0]!.single.weeks, WeekPattern.odd);
      expect(result.schedule[1]!.single.weeks, WeekPattern.even);
      expect(TimetableCsv.export(result.schedule), contains(',odd'));
    });

    test('an Excel sheet is read like a CSV file', () {
      final text = TimetableCsv.fromTable([
        TimetableCsv.header.split(','),
        [
          'Wednesday',
          '14:00:00',
          '16:00:00',
          'Networks, lab',
          'Dr C',
          '',
          '',
          '',
          'all',
        ],
        ['', '', '', '', '', '', '', '', ''],
      ]);
      final result = TimetableCsv.parse(text, room: 'B-03');
      expect(result.problems, isEmpty);
      expect(result.schedule[2]!.single.subject, 'Networks, lab');
      expect(TimetableCsv.templateRows(), isNotEmpty);
    });
  });

  group('Closed days', () {
    final monday = DateTime(2026, 11, 23);

    test('a holiday has no classes and no free times', () {
      final lab = exampleLab()
        ..applyHolidays(const [
          Holiday(
            id: 'h',
            name: 'Holiday',
            from: '2026-11-23',
            to: '2026-11-24',
          ),
        ]);
      expect(lab.classesOn(monday), isEmpty);
      expect(lab.freeTimesOn(monday), isEmpty);
      expect(lab.closedReason(monday), 'Closed: Holiday');
      expect(lab.bookingsOnClosedDays().map((b) => b.id), ['booking-1']);
      expect(lab.closedReason(DateTime(2026, 11, 25)), isNull);
    });

    test('a weekday always closed cannot be booked', () {
      final lab = exampleLab();
      lab.applySettings(lab.settings.copyWith(closedWeekdays: {6}));
      final sunday = DateTime(2026, 11, 29);
      expect(lab.closedReason(sunday), isNotNull);
      expect(lab.freeTimesOn(sunday), isEmpty);
    });

    test('only an administrator adds them, with real days in order', () async {
      final backend = FakeBackend();
      final lab = exampleLab(backend: backend);
      const ok = Holiday(
        id: 'h1',
        name: ' Deepavali ',
        from: '2026-11-08',
        to: '2026-11-08',
      );
      expect(await lab.saveHoliday(ok), isNull);
      expect((backend.writes.single.$2! as Holiday).name, 'Deepavali');
      expect(
        await lab.saveHoliday(
          const Holiday(
            id: 'h2',
            name: 'x',
            from: '2026-11-09',
            to: '2026-11-08',
          ),
        ),
        isNotNull,
      );
      final staff = exampleLab(role: UserRole.viewer, backend: FakeBackend());
      expect(await staff.saveHoliday(ok), isNotNull);
      expect(LabTime.key(monday), '2026-11-23');
    });
  });

  group('Fixing a problem', () {
    test('what was done and a photo go with it', () async {
      final backend = FakeBackend();
      final lab = exampleLab(backend: backend);
      final item = HealthItem(
        id: 'h1',
        fromBoard: false,
        location: 'Bench 2',
        note: 'Lamp out',
        open: true,
        createdAt: DateTime(2026, 11, 23),
      );
      expect(
        await lab.markFixed(
          item,
          note: ' New bulb ',
          photoPng: Uint8List.fromList([1, 2, 3]),
        ),
        isNull,
      );
      expect(backend.writes.single.$2, (
        id: 'h1',
        note: 'New bulb',
        photo: true,
      ));
      expect(await lab.markFixed(item, note: 'x' * 301), isNotNull);
    });
  });

  group('Own profile', () {
    test('a Malaysian mobile number, or none', () async {
      final backend = FakeBackend();
      final lab = exampleLab(role: UserRole.student, backend: backend);
      expect(await lab.saveMyPhone('012-345 6789'), isNull);
      expect(backend.writes.last, ('my phone', '60123456789'));
      expect(await lab.saveMyPhone(''), isNull);
      expect(backend.writes.last, ('my phone', ''));
      expect(await lab.saveMyPhone('+65 9123 4567'), isNotNull);
      expect(backend.writes.length, 2);
    });

    test('a small photo only', () async {
      final backend = FakeBackend();
      final lab = exampleLab(role: UserRole.student, backend: backend);
      expect(await lab.saveMyPhoto(Uint8List(2000)), isNull);
      expect(await lab.saveMyPhoto(Uint8List(200000)), isNotNull);
      expect(backend.writes.single, ('my photo', 2000));
    });
  });
}
