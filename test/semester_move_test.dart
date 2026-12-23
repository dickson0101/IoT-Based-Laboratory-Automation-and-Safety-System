import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lab_monitoring_system/logic/lab_time.dart';
import 'package:lab_monitoring_system/models/lab_models.dart';
import 'package:lab_monitoring_system/models/semester.dart';
import 'package:lab_monitoring_system/logic/timetable_csv.dart';
import 'package:lab_monitoring_system/screens/import_dialog.dart';
import 'package:lab_monitoring_system/state/lab_state.dart';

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
  group('Semesters', () {
    final sem1 = Semester(
      id: 's1',
      name: 'Semester 1',
      from: '2026-09-01',
      to: '2026-12-20',
      week: {
        0: [lesson('a', '9:00 AM', '11:00 AM')],
      },
    );
    final sem2 = Semester(
      id: 's2',
      name: 'Semester 2',
      from: '2027-01-04',
      to: '2027-05-01',
      week: {
        0: [lesson('z', '2:00 PM', '4:00 PM')],
      },
    );

    test('each day takes the classes of its own semester', () {
      final lab = exampleLab()..applySemesters([sem2, sem1]);
      expect(lab.semesters.first.id, 's1');
      final monday = LabTime.day(lab.labNow); // Monday 23 Nov 2026
      expect(lab.classesOn(monday).single.id, 'a');
      expect(lab.classesOn(DateTime.utc(2027, 1, 11)).single.id, 'z');
      // Between semesters: no weekly classes.
      expect(lab.classesOn(DateTime.utc(2026, 12, 28)), isEmpty);
      expect(lab.semesterOn(DateTime.utc(2026, 12, 28)), isNull);
      expect(lab.currentSemester!.id, 's1');
      expect(lab.schedule[0]!.single.id, 'a');
    });

    test('classes are added to the semester shown', () async {
      final backend = FakeBackend();
      final lab = exampleLab(backend: backend)..applySemesters([sem1, sem2]);
      expect(
        await lab.putClass(0, lesson('n', '8:00 AM', '9:00 AM'), into: sem2),
        isNull,
      );
      expect(backend.writes.single, ('timetable', 's2'));
    });

    test('with no semester, classes cannot be added', () async {
      final lab = exampleLab()..applySemesters(const []);
      expect(
        await lab.putClass(0, lesson('n', '8:00 AM', '9:00 AM')),
        contains('no semester'),
      );
    });

    test('a new semester: a name, days in order, no overlap', () async {
      final backend = FakeBackend();
      final lab = exampleLab(backend: backend)..applySemesters([sem1]);
      Future<String?> save(String name, String from, String to) =>
          lab.saveSemester(Semester(id: 'new', name: name, from: from, to: to));
      expect(await save('', '2027-01-04', '2027-05-01'), isNotNull);
      expect(await save('S2', '2027-05-01', '2027-01-04'), isNotNull);
      expect(await save('S2', '2026-12-01', '2027-05-01'), contains('overlap'));
      expect(await save('S2', '2027-01-04', '2028-05-01'), isNotNull);
      expect(backend.writes, isEmpty);
      expect(await save(' S2 ', '2027-01-04', '2027-05-01'), isNull);
      final saved = backend.writes.single.$2! as Semester;
      expect(saved.name, 'S2');
      expect(saved.classCount, 0);
    });

    test('a new semester may start with a copy of the classes', () async {
      final backend = FakeBackend();
      final lab = exampleLab(backend: backend)..applySemesters([sem1]);
      await lab.saveSemester(
        const Semester(
          id: 'new',
          name: 'S2',
          from: '2027-01-04',
          to: '2027-05-01',
        ),
        copyFrom: sem1,
      );
      final saved = backend.writes.single.$2! as Semester;
      expect(saved.week[0]!.single.id, 'a');
    });

    test('a booking is under a class only in that semester', () {
      final lab = exampleLab()..applySemesters([sem1, sem2]);
      // The example booking: Monday 23 Nov, 12 to 1, in semester 1.
      final noon = {
        0: [lesson('n', '12:00 PM', '1:00 PM')],
      };
      expect(lab.bookingsUnder(noon, within: sem1), hasLength(1));
      expect(lab.bookingsUnder(noon, within: sem2), isEmpty);
    });

    testWidgets('an import asks which semester, so semester 2 can go in '
        'early', (tester) async {
      final lab = exampleLab()..applySemesters([sem1, sem2]);
      (String, Semester)? got;
      await tester.pumpWidget(
        LabScope(
          state: lab,
          child: MaterialApp(
            home: Builder(
              builder: (context) => TextButton(
                onPressed: () async => got = await showDialog(
                  context: context,
                  builder: (_) => ImportDialog(
                    result: TimetableImport(
                      {
                        0: [lesson('x', '9:00 AM', '10:00 AM')],
                      },
                      const [],
                      1,
                    ),
                    what: 'file',
                    initial: sem1,
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(
        find.text('Which semester are these classes for?'),
        findsOneWidget,
      );
      expect(find.text('New semester'), findsOneWidget);
      await tester.tap(find.text('Semester 1 (now)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Semester 2').last);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Replace the classes of Semester 2'),
        findsOneWidget,
      );
      await tester.tap(find.text('Replace'));
      await tester.pumpAndSettle();
      expect(got!.$1, 'replace');
      expect(got!.$2.id, 's2');
    });

    test('only an administrator manages semesters', () async {
      final lab = exampleLab(role: UserRole.viewer)..applySemesters([sem1]);
      expect(await lab.saveSemester(sem2), isNotNull);
      expect(await lab.removeSemester(sem1), isNotNull);
    });
  });

  group('Moving a class', () {
    final week = {
      0: [
        lesson('a', '9:00 AM', '11:00 AM'),
        lesson('b', '2:00 PM', '4:00 PM'),
      ],
    };

    test('staff move it in one change', () async {
      final backend = FakeBackend()..storedWeek = {...week};
      final lab = exampleLab(role: UserRole.administrator, backend: backend);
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
