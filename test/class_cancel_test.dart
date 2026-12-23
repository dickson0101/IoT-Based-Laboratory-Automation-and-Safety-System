import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lab_monitoring_system/logic/lab_time.dart';
import 'package:lab_monitoring_system/logic/timetable_csv.dart';
import 'package:lab_monitoring_system/models/lab_models.dart';
import 'package:lab_monitoring_system/widgets/schedule_card.dart';

import 'support/example_lab.dart';

void main() {
  group('Cancelling one class on one day', () {
    test(
      'staff cancel with a reason; it is that date and that class',
      () async {
        final backend = FakeBackend();
        final lab = exampleLab(role: UserRole.administrator, backend: backend);
        final today = LabTime.day(lab.labNow);
        final entry = lab.schedule[0]![1];
        expect(
          await lab.cancelClass(today, entry, ' Lecturer on leave '),
          isNull,
        );
        expect(backend.writes.single.$1, 'cancelClass');
        expect(backend.writes.single.$2, (
          '2026-11-23',
          'class-2',
          'Lecturer on leave',
        ));
        expect(await lab.restoreClass(today, entry), isNull);
        expect(backend.writes.last.$1, 'restoreClass');
      },
    );

    test('staff can too; students cannot', () async {
      final staff = FakeBackend();
      final lecturer = exampleLab(role: UserRole.viewer, backend: staff);
      expect(
        await lecturer.cancelClass(
          LabTime.day(lecturer.labNow),
          lecturer.schedule[0]!.first,
          'Away',
        ),
        isNull,
      );
      expect(staff.writes.single.$1, 'cancelClass');

      final backend = FakeBackend();
      final lab = exampleLab(role: UserRole.student, backend: backend);
      final entry = lab.schedule[0]!.first;
      expect(
        await lab.cancelClass(LabTime.day(lab.labNow), entry, 'x'),
        isNotNull,
      );
      expect(backend.writes, isEmpty);
    });

    test('a cancellation counts only on its own date', () {
      final lab = exampleLab()
        ..applyCancellations({
          '2026-11-23': {'class-2': 'Lecturer on leave'},
        });
      final entry = lab.schedule[0]![1];
      final today = LabTime.day(lab.labNow);
      expect(lab.cancelReason(today, entry), 'Lecturer on leave');
      expect(
        lab.cancelReason(today.add(const Duration(days: 7)), entry),
        isNull,
      );
      expect(lab.cancelReason(today, lab.schedule[0]!.first), isNull);
    });

    testWidgets('the card says so, struck through, with Undo', (tester) async {
      var undone = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ScheduleCard(
              entry: const ScheduleEntry(
                id: 'a',
                subject: 'Embedded Systems',
                startTime: '9:00 AM',
                endTime: '11:00 AM',
                lecturer: '',
                room: '',
                code: 'EEE3013',
              ),
              preparationMinutes: 15,
              cancelReason: 'Lecturer on leave',
              onRestore: () => undone = true,
            ),
          ),
        ),
      );
      expect(find.text('EEE3013'), findsOneWidget);
      expect(
        find.text('Cancelled this day: Lecturer on leave'),
        findsOneWidget,
      );
      expect(find.textContaining('Cooling starts'), findsNothing);
      final subject = tester.widget<Text>(find.text('Embedded Systems'));
      expect(subject.style?.decoration, TextDecoration.lineThrough);
      await tester.tap(find.text('Undo'));
      expect(undone, isTrue);
    });
  });

  group('Course code', () {
    test('read from the last CSV column, and older files still work', () {
      final result = TimetableCsv.parse(
        '${TimetableCsv.header}\n'
        'Monday,09:00,11:00,Embedded Systems,Dr. Irene,ES-3A,30,eee3013\n'
        'Tuesday,09:00,11:00,Networks,Dr. Lee,,\n',
        room: 'Lab',
      );
      expect(result.count, 2);
      expect(result.schedule[0]!.single.code, 'EEE3013');
      expect(result.schedule[1]!.single.code, isNull);
    });

    test('exported, and short names prefer it', () {
      const entry = ScheduleEntry(
        id: 'a',
        subject: 'Embedded Systems',
        startTime: '9:00 AM',
        endTime: '11:00 AM',
        lecturer: 'Dr. Irene',
        room: '',
        code: 'EEE3013',
      );
      expect(entry.shortName, 'EEE3013');
      expect(entry.copyWith(code: '').shortName, 'Embedded Systems');
      expect(
        TimetableCsv.export({
          0: [entry],
        }),
        contains(',EEE3013'),
      );
    });

    test('photo rows carry it to the CSV check', () {
      final result = TimetableCsv.parse(
        TimetableCsv.fromRows([
          ['Monday', '09:00', '11:00', 'Embedded Systems', '', '', 'EEE3013'],
        ]),
        room: 'Lab',
      );
      expect(result.schedule[0]!.single.code, 'EEE3013');
    });
  });
}
