import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lab_monitoring_system/data/phone_alerts.dart';
import 'package:lab_monitoring_system/logic/timetable_photo.dart';
import 'package:lab_monitoring_system/models/lab_models.dart';
import 'package:lab_monitoring_system/models/lab_records.dart';
import 'package:lab_monitoring_system/models/lab_status.dart';

import 'support/example_lab.dart';

void main() {
  group('Timetable photo: the grid placed by the program', () {
    // Days across the top, "0800 / 0900" rows down the side.
    const pieces = [
      FoundText('MON', 200, 50, 260, 70),
      FoundText('TUE', 400, 50, 460, 70),
      FoundText('0800 / 0900', 20, 100, 140, 120),
      FoundText('0900 / 1000', 20, 180, 140, 200),
      FoundText('1000 / 1100', 20, 260, 140, 280),
      FoundText('EEE3013 / Embedded', 190, 100, 340, 140),
      FoundText('PHY1001 / Physics', 390, 180, 540, 340),
    ];

    test('each class gets its day and its times', () {
      final hints = TimetablePhoto.gridHints(pieces);
      expect(hints[pieces[5]], 'Mon, 08:00-09:00');
      // Reaching over two rows.
      expect(hints[pieces[6]], 'Tue, 09:00-11:00');
      expect(hints.containsKey(pieces[0]), isFalse);
    });

    test('labels like 8am and 2.30pm count too; no labels, no hints', () {
      final hints = TimetablePhoto.gridHints(const [
        FoundText('Monday', 200, 50, 260, 70),
        FoundText('Tuesday', 400, 50, 460, 70),
        FoundText('8am', 20, 100, 60, 120),
        FoundText('2.30pm', 20, 180, 80, 200),
        FoundText('Lab', 390, 180, 540, 200),
      ]);
      expect(hints.values.single, 'Tue, 14:30-15:30');
      expect(
        TimetablePhoto.gridHints(const [FoundText('Lab', 0, 0, 10, 10)]),
        isEmpty,
      );
    });

    test('the layout sent carries the hints', () {
      expect(
        TimetablePhoto.describeLayout(pieces),
        contains('EEE3013 / Embedded [Mon, 08:00-09:00]'),
      );
    });
  });

  group('Phone notifications', () {
    test('an alarm says what it is, and demo ones say so', () {
      expect(alarmNotice({'title': 'Smoke detected'}).$1, 'Smoke detected');
      expect(
        alarmNotice({'title': 'Smoke detected', 'demo': true}).$1,
        'Demo: Smoke detected',
      );
      expect(alarmNotice({}).$2, contains('999'));
    });

    test('your booking cancelled by someone else, and why', () {
      final booking = {
        'date': '2026-12-03',
        'purpose': 'FYP testing',
        'byName': 'Sam',
        'changes': [
          {'kind': 'cancelled', 'start': 600, 'end': 660, 'byName': 'Sam'},
          {
            'kind': 'cancelled',
            'start': 720,
            'end': 780,
            'byName': 'Ada Admin',
            'reason': 'Exam',
          },
        ],
      };
      // Their own cancellation does not count.
      expect(cancelledByOthers(booking), 1);
      final (title, body) = cancelNotice(booking);
      expect(title, 'Your booking was cancelled');
      expect(body, 'Thu 3 Dec, 12:00 to 13:00 · FYP testing · Reason: Exam');
    });

    test('a request answered, and alarms tell students to keep out', () {
      expect(
        answerNotice({
          'status': 'approved',
          'date': '2026-12-03',
          'start': 600,
          'end': 720,
        }),
        ('Booking request approved', 'Thu 3 Dec, 10:00 to 12:00'),
      );
      expect(
        answerNotice({'status': 'declined'}).$1,
        'Booking request declined',
      );
      expect(alarmNotice({}, student: true).$2, startsWith('Stay out'));
    });

    test('a reported problem says where, what and who', () {
      expect(
        problemNotice({
          'location': 'Bench 2',
          'note': 'Socket loose',
          'byName': 'Sam',
        }),
        ('Problem reported: Bench 2', 'Socket loose · by Sam'),
      );
    });
  });

  group('People', () {
    final item = HealthItem(
      id: 'h1',
      fromBoard: false,
      location: 'Bench 2',
      note: 'Socket loose',
      open: true,
      createdAt: DateTime(2026, 12, 3),
    );

    test(
      'technicians mark problems fixed; lecturers and students report',
      () async {
        final tech = FakeBackend();
        final lab = exampleLab(role: UserRole.technician, backend: tech);
        expect(await lab.markFixed(item, photoPng: Uint8List(3)), isNull);
        expect(tech.writes.single.$1, 'fixed');
        for (final role in [UserRole.viewer, UserRole.student]) {
          final other = exampleLab(role: role, backend: FakeBackend());
          expect(await other.markFixed(item), isNotNull, reason: role.label);
          expect(other.canFixProblems, isFalse);
        }
      },
    );

    test('a lecturer cancels only their own class', () async {
      ScheduleEntry by(String lecturer) => ScheduleEntry(
        id: 'c-$lecturer',
        subject: 'Circuits',
        startTime: '15:00',
        endTime: '17:00',
        lecturer: lecturer,
        room: 'B-03',
      );
      final mine = by(' example lecturer ');
      final theirs = by('Dr. Other');
      final backend = FakeBackend();
      final lecturer = exampleLab(role: UserRole.viewer, backend: backend);
      final day = lecturer.labNow.add(const Duration(days: 1));
      expect(lecturer.canCancelClass(mine), isTrue);
      expect(lecturer.canCancelClass(theirs), isFalse);
      expect(await lecturer.cancelClass(day, mine, 'Away'), isNull);
      expect(backend.writes.single.$1, 'cancelClass');
      expect(await lecturer.cancelClass(day, theirs, 'Away'), isNotNull);
      expect(await lecturer.restoreClass(day, theirs), isNotNull);
      // An administrator cancels any class; technicians and students none.
      expect(exampleLab().canCancelClass(theirs), isTrue);
      for (final role in [UserRole.technician, UserRole.student]) {
        expect(exampleLab(role: role).canCancelClass(mine), isFalse);
      }
    });

    test('an import names the lecturers who have no account yet', () {
      ScheduleEntry by(String lecturer) => ScheduleEntry(
        id: 'c-$lecturer',
        subject: 'Circuits',
        startTime: '09:00',
        endTime: '11:00',
        lecturer: lecturer,
        room: 'B-03',
      );
      final lab = exampleLab();
      expect(
        lab.lecturersWithoutAccount({
          0: [by('Example Lecturer'), by('Dr. New')],
          1: [by('example administrator'), by(' dr. new '), by('')],
          // A technician's name is not a lecturer's account.
          2: [by('Example Technician')],
        }),
        ['Dr. New', 'Example Technician'],
      );
    });

    test('a cancellation seen once is remembered on the account', () async {
      final backend = FakeBackend();
      final lab = exampleLab(role: UserRole.student, backend: backend);
      expect(await lab.markNoticesSeen(['b1/600']), isNull);
      expect(backend.writes.single.$1, 'seen');
      expect(backend.writes.single.$2, ['b1/600']);
    });

    test('only an administrator renames themself', () async {
      final backend = FakeBackend();
      final admin = exampleLab(backend: backend);
      expect(await admin.saveMyName('  Dickson Lee '), isNull);
      expect((backend.writes.single.$2! as LabUser).name, 'Dickson Lee');
      expect(await admin.saveMyName(' '), isNotNull);
      final staff = exampleLab(role: UserRole.viewer, backend: FakeBackend());
      expect(await staff.saveMyName('X'), isNotNull);
    });
  });

  group('Keep a light on', () {
    test('the request says for how long, 12 hours at most', () async {
      final backend = FakeBackend();
      final lab = exampleLab(backend: backend);
      expect(await lab.switchSlot(1, on: true, holdMinutes: 120), isNull);
      final fields = backend.writes.single.$2! as Map<String, Object?>;
      expect(fields['holdMinutes'], 120);
      expect(fields['mode'], 'manual');
      expect(await lab.switchSlot(1, on: true, holdMinutes: 800), isNotNull);
      final plain = FakeBackend();
      await exampleLab(backend: plain).switchSlot(1, on: true);
      expect(
        (plain.writes.single.$2! as Map<String, Object?>).containsKey(
          'holdMinutes',
        ),
        isFalse,
      );
    });

    test('the board says until when', () {
      final until = DateTime.utc(2026, 12, 3, 9, 30);
      final status = LabStatus.fromMap({
        'schema': 2,
        'slots': {
          '1': {
            'on': true,
            'mode': 'manual',
            'reason': 'manual',
            'kind': 'light',
            'heldUntil': until,
          },
        },
      }, toDate: (v) => v is DateTime ? v : null);
      expect(status.slots[1]!.heldUntil, until);
    });
  });

  group('How far ahead people can book', () {
    test('the administrator sets it; nothing after that day is free', () {
      final lab = exampleLab(role: UserRole.student);
      lab.applySettings(lab.settings.copyWith(bookAheadDays: 3));
      // Monday 23 November: up to Thursday 26.
      expect(lab.lastBookableDay, DateTime.utc(2026, 11, 26));
      expect(lab.freeTimesOn(DateTime(2026, 11, 27)), isEmpty);
      expect(lab.freeTimesOn(DateTime(2026, 11, 25)), isNotEmpty);
    });
  });
}
