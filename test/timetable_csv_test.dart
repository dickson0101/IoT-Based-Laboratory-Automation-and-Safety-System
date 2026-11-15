import 'package:flutter_test/flutter_test.dart';
import 'package:lab_monitoring_system/logic/timetable_csv.dart';
import 'package:lab_monitoring_system/models/lab_models.dart';
import 'package:lab_monitoring_system/state/lab_state.dart';

void main() {
  group('Timetable CSV import', () {
    test('reads days, times and optional columns', () {
      final result = TimetableCsv.parse(
        'day,start,end,subject,lecturer,group,enrolled\n'
        'Monday,09:00,11:00,Embedded Systems,Dr. Irene,ES-3A,30\n'
        'wed,2:30 PM,17:00,Networks Lab,Mr. Faizal,,\n'
        '5,08:00,10:00,Databases,Ms. Aina\n',
        room: 'Lab B-03',
      );

      expect(result.problems, isEmpty);
      expect(result.count, 3);
      final monday = result.schedule[0]!.single;
      expect(monday.subject, 'Embedded Systems');
      expect(monday.timeRange, '9:00 AM - 11:00 AM');
      expect(monday.group, 'ES-3A');
      expect(monday.enrolled, 30);
      expect(monday.room, 'Lab B-03');
      expect(result.schedule[2]!.single.timeRange, '2:30 PM - 5:00 PM');
      expect(result.schedule[2]!.single.group, isNull);
      expect(result.schedule[4]!.single.subject, 'Databases');
    });

    test('a cell with a comma can be quoted', () {
      final result = TimetableCsv.parse(
        'Tuesday,10:00,12:00,"Circuits, Lab 2","Lim, Dr."\n',
        room: 'Lab',
      );

      expect(result.schedule[1]!.single.subject, 'Circuits, Lab 2');
      expect(result.schedule[1]!.single.lecturer, 'Lim, Dr.');
    });

    test('bad rows are skipped with a reason, good rows are kept', () {
      final result = TimetableCsv.parse(
        'day,start,end,subject,lecturer\n'
        'Funday,09:00,10:00,A,B\n'
        'Monday,9am,10:00,A,B\n'
        'Monday,11:00,10:00,A,B\n'
        'Monday,09:00,10:00,Good class,B\n',
        room: 'Lab',
      );

      expect(result.count, 1);
      expect(result.problems, hasLength(3));
      expect(result.problems.first, startsWith('Line 2:'));
      expect(result.schedule[0]!.single.subject, 'Good class');
    });
  });

  group('Timetable CSV export', () {
    test('what is exported reads back the same', () {
      const entry = ScheduleEntry(
        id: 'x',
        subject: 'Robotics, Part 1',
        startTime: '2:00 PM',
        endTime: '4:30 PM',
        lecturer: 'Dr. Lim',
        room: 'Lab',
        status: ScheduleStatus.upcoming,
        group: 'R-1',
        enrolled: 20,
      );

      final csv = TimetableCsv.export({
        3: [entry],
      });
      expect(csv, contains('Thursday,14:00,16:30,"Robotics, Part 1"'));

      final back = TimetableCsv.parse(csv, room: 'Lab').schedule[3]!.single;
      expect(back.subject, entry.subject);
      expect(back.timeRange, entry.timeRange);
      expect(back.enrolled, 20);
    });
  });

  group('Timetable drives class timing', () {
    // 10 Nov 2026 is a Tuesday (day 1).
    LabState labWith(String csv) =>
        LabState(demoData: false)
          ..setSchedule(TimetableCsv.parse(csv, room: 'Lab').schedule);

    test('a class on now is in progress', () {
      final lab = labWith('Tuesday,09:00,11:00,Robotics,Dr. Lim');

      lab.updateClassTiming(DateTime(2026, 11, 10, 10, 15));

      expect(lab.classInProgress, isTrue);
    });

    test('minutes until the next class later today', () {
      final lab = labWith(
        'Tuesday,09:00,10:00,A,B\n'
        'Tuesday,14:00,16:00,C,D',
      );

      lab.updateClassTiming(DateTime(2026, 11, 10, 13, 20));

      expect(lab.classInProgress, isFalse);
      expect(lab.minutesUntilNextClass, 40);
    });

    test('a class on another day does not count today', () {
      final lab = labWith('Monday,09:00,17:00,A,B');

      lab.updateClassTiming(DateTime(2026, 11, 10, 10, 0));

      expect(lab.classInProgress, isFalse);
      expect(lab.minutesUntilNextClass, 24 * 60);
    });
  });
}
