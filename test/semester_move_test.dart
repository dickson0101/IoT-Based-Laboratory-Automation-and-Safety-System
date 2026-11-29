import 'package:flutter_test/flutter_test.dart';
import 'package:lab_monitoring_system/logic/class_move.dart';
import 'package:lab_monitoring_system/logic/lab_time.dart';
import 'package:lab_monitoring_system/models/lab_models.dart';
import 'package:lab_monitoring_system/models/lab_records.dart';

import 'support/example_lab.dart';

ScheduleEntry lesson(String id, String start, String end) => ScheduleEntry(
  id: id,
  subject: id,
  startTime: start,
  endTime: end,
  lecturer: '',
  room: '',
);

void main() {
  group('Semester', () {
    test('the weekly classes count only between the dates', () {
      const s = LabSettings(
        semesterFrom: '2026-09-01',
        semesterTo: '2026-12-20',
      );
      expect(s.inSemester('2026-08-31'), isFalse);
      expect(s.inSemester('2026-09-01'), isTrue);
      expect(s.inSemester('2026-12-20'), isTrue);
      expect(s.inSemester('2026-12-21'), isFalse);
      expect(const LabSettings().inSemester('2030-01-01'), isTrue);
      expect(s.copyWith(noSemester: true).semesterFrom, isNull);
    });

    test('outside it, no classes are shown or block bookings', () {
      final lab = exampleLab()
        ..applySettings(
          const LabSettings(
            semesterFrom: '2026-12-01',
            semesterTo: '2027-03-31',
          ),
        );
      final today = LabTime.day(lab.labNow); // Monday 23 Nov 2026
      expect(lab.classesOn(today), isEmpty);
      lab.applySettings(const LabSettings());
      expect(lab.classesOn(today), hasLength(2));
    });
  });

  group('Moving a class', () {
    final week = {
      0: [
        lesson('a', '9:00 AM', '11:00 AM'),
        lesson('b', '2:00 PM', '4:00 PM'),
      ],
    };

    test('only starts where the whole class fits, nowhere it already is', () {
      final starts = freeStartsFor(
        week[0]!.first,
        0,
        week,
        openFrom: 8 * 60,
        openTo: 18 * 60,
      );
      // Monday: anywhere it fits around b, except where it is (9:00).
      expect(starts[0], [480, 510, 570, 600, 630, 660, 690, 720, 960]);
      // Tuesday is empty: 8:00 to 16:00.
      expect(starts[1]!.first, 480);
      expect(starts[1]!.last, 960);
    });

    test('staff move it in one change', () async {
      final backend = FakeBackend()..storedWeek = {...week};
      final lab = exampleLab(role: UserRole.technician, backend: backend);
      final moved = week[0]!.first.copyWith(
        startTime: '10:00 AM',
        endTime: '12:00 PM',
      );
      expect(await lab.moveClass(0, 2, moved), isNull);
      expect(backend.writes.single.$1, 'timetable');
      expect([for (final e in backend.storedWeek[0]!) e.id], ['b']);
      expect(backend.storedWeek[2]!.single.startTime, '10:00 AM');
    });

    test('students cannot', () async {
      final backend = FakeBackend();
      final lab = exampleLab(role: UserRole.student, backend: backend);
      expect(await lab.moveClass(0, 2, week[0]!.first), isNotNull);
      expect(backend.writes, isEmpty);
    });
  });
}
