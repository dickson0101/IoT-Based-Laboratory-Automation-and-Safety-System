// Report cases for 5.3.1. Synthetic inputs and an in-memory backend only.
// No Firebase, AI API, ESP32 or physical sensor is contacted.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:lab_monitoring_system/logic/alarm_advice.dart';
import 'package:lab_monitoring_system/logic/report.dart';
import 'package:lab_monitoring_system/logic/timetable_csv.dart';
import 'package:lab_monitoring_system/models/device_reading.dart';
import 'package:lab_monitoring_system/models/lab_models.dart';
import 'package:lab_monitoring_system/models/lab_records.dart';
import 'package:lab_monitoring_system/models/lab_status.dart';
import 'package:lab_monitoring_system/state/lab_state.dart';

import 'support/example_lab.dart';

void observed(String id, Object data) =>
    print('REPORT_OBSERVATION ${jsonEncode({'id': id, 'actual': data})}');

final monday = DateTime.utc(2026, 11, 23);
final tuesday = DateTime.utc(2026, 11, 24);

LabState emptyLab(FakeBackend backend) =>
    exampleLab(role: UserRole.student, backend: backend)
      ..applySchedule(const {})
      ..applyBookings(const []);

Future<String?> reserve(
  LabState lab,
  DateTime day,
  int start,
  int end, [
  String purpose = 'Study',
]) => lab.book(day: day, start: start, end: end, purpose: purpose);

List<DeviceReading> readings(int count) => [
  for (var i = 0; i < count; i++)
    DeviceReading(
      temperatureC: 26,
      humidityPercent: 60,
      lightLux: null,
      pirMotion: false,
      radarPresent: false,
      smokeMilliVolts: 260,
      recordedAt: exampleNow.add(Duration(minutes: i)),
    ),
];

void main() {
  test('UT-01 Past calendar date', () async {
    final b = FakeBackend();
    final lab = emptyLab(b);
    final error = await reserve(lab, DateTime.utc(2026, 11, 22), 600, 630);
    expect(error, 'That time is no longer free.');
    expect(b.writes, isEmpty);
    observed('UT-01', {'error': error, 'writes': b.writes.length});
  });
  test('UT-02 Past time today', () async {
    final b = FakeBackend();
    final lab = emptyLab(b);
    final error = await reserve(lab, monday, 540, 570);
    expect(error, 'That time is no longer free.');
    expect(b.writes, isEmpty);
    observed('UT-02', {'error': error, 'writes': b.writes.length});
  });
  test('UT-03 Valid future half hour', () async {
    final b = FakeBackend();
    final lab = emptyLab(b);
    final error = await reserve(lab, tuesday, 600, 630, ' Study ');
    expect(error, isNull);
    expect(b.writes.single.$1, 'book');
    observed('UT-03', {'error': error, 'operation': b.writes.single.$1});
  });
  test('UT-04 End time must follow start', () async {
    final b = FakeBackend();
    final lab = emptyLab(b);
    final errors = [
      await reserve(lab, tuesday, 600, 600),
      await reserve(lab, tuesday, 600, 570),
    ];
    expect(errors, everyElement('That time is no longer free.'));
    expect(b.writes, isEmpty);
    observed('UT-04', {'errors': errors, 'writes': b.writes.length});
  });
  test('UT-05 Half hour alignment', () async {
    final b = FakeBackend();
    final lab = emptyLab(b);
    final errors = [
      await reserve(lab, tuesday, 615, 660),
      await reserve(lab, tuesday, 600, 645),
    ];
    expect(errors, everyElement('That time is no longer free.'));
    expect(b.writes, isEmpty);
    observed('UT-05', {'errors': errors, 'writes': b.writes.length});
  });
  test('UT-06 Class and booking conflicts', () async {
    final b = FakeBackend();
    final lab = exampleLab(backend: b);
    final errors = [
      await reserve(lab, monday, 600, 630),
      await reserve(lab, monday, 720, 750),
    ];
    expect(errors, everyElement('That time is no longer free.'));
    expect(b.writes, isEmpty);
    observed('UT-06', {'errors': errors, 'writes': b.writes.length});
  });
  test('UT-07 Empty booking purpose', () async {
    final b = FakeBackend();
    final lab = emptyLab(b);
    final error = await reserve(lab, tuesday, 600, 630, '  ');
    expect(error, 'Say what the lab is for.');
    expect(b.writes, isEmpty);
    observed('UT-07', {'error': error, 'writes': b.writes.length});
  });
  test('UT-08 Purpose length boundary', () async {
    final b = FakeBackend();
    final lab = emptyLab(b);
    final at80 = await reserve(lab, tuesday, 600, 630, 'x' * 80);
    final at81 = await reserve(lab, tuesday, 600, 630, 'x' * 81);
    expect(at80, isNull);
    expect(at81, 'Keep it under 80 characters.');
    expect(b.writes, hasLength(1));
    observed('UT-08', {
      'length80': at80,
      'length81': at81,
      'writes': b.writes.length,
    });
  });
  test('UT-09 Daily allowance boundary', () async {
    final operations = <String>[];
    for (final length in [90, 120, 150]) {
      final b = FakeBackend();
      final lab = emptyLab(b);
      expect(await reserve(lab, tuesday, 600, 600 + length), isNull);
      operations.add(b.writes.single.$1);
    }
    expect(operations, ['book', 'book', 'request']);
    observed('UT-09', {
      'minutes': [90, 120, 150],
      'operations': operations,
    });
  });
  test('UT-10 Weekly closure and holiday', () {
    final weekly = emptyLab(FakeBackend());
    weekly.applySettings(weekly.settings.copyWith(closedWeekdays: {1}));
    final holiday = emptyLab(FakeBackend());
    holiday.applyHolidays(const [
      Holiday(
        id: 'h',
        name: 'School closure',
        from: '2026-11-24',
        to: '2026-11-24',
      ),
    ]);
    expect(weekly.freeTimesOn(tuesday), isEmpty);
    expect(holiday.freeTimesOn(tuesday), isEmpty);
    observed('UT-10', {
      'weeklyFree': weekly.freeTimesOn(tuesday).length,
      'holidayFree': holiday.freeTimesOn(tuesday).length,
    });
  });
  test('UT-11 Class cancellation ownership', () {
    const mine = ScheduleEntry(
      id: 'mine',
      subject: 'Circuits',
      startTime: '09:00',
      endTime: '11:00',
      lecturer: ' example lecturer ',
      room: 'Lab',
    );
    final other = mine.copyWith(lecturer: 'Dr Other');
    final lecturer = exampleLab(role: UserRole.viewer);
    final actual = [
      lecturer.canCancelClass(mine),
      lecturer.canCancelClass(other),
      exampleLab().canCancelClass(other),
      exampleLab(role: UserRole.technician).canCancelClass(mine),
      exampleLab(role: UserRole.student).canCancelClass(mine),
    ];
    expect(actual, [true, false, true, false, false]);
    observed('UT-11', actual);
  });
  test('UT-12 Repair permission', () async {
    const roles = [
      UserRole.administrator,
      UserRole.technician,
      UserRole.viewer,
      UserRole.student,
    ];
    final item = HealthItem(
      id: 'h1',
      fromBoard: false,
      location: 'Bench 2',
      note: 'Loose socket',
      open: true,
      createdAt: exampleNow,
    );
    final operations = <String>[];
    for (final role in roles) {
      final b = FakeBackend();
      final lab = exampleLab(role: role, backend: b);
      final error = await lab.markFixed(item, note: 'Repaired');
      if (role == UserRole.administrator || role == UserRole.technician) {
        expect(error, isNull);
        expect(b.writes.single.$1, 'fixed');
      } else {
        expect(error, isNotNull);
        expect(b.writes, isEmpty);
      }
      operations.add(b.writes.isEmpty ? 'refused' : b.writes.single.$1);
    }
    observed('UT-12', operations);
  });
  test('UT-13 Repair note length boundary', () async {
    final b = FakeBackend();
    final lab = exampleLab(role: UserRole.technician, backend: b);
    final item = HealthItem(
      id: 'h1',
      fromBoard: false,
      location: 'Bench 2',
      note: 'Loose socket',
      open: true,
      createdAt: exampleNow,
    );
    final at300 = await lab.markFixed(item, note: 'x' * 300);
    final at301 = await lab.markFixed(item, note: 'x' * 301);
    expect(at300, isNull);
    expect(at301, 'Keep it under 300 characters.');
    expect(b.writes, hasLength(1));
    observed('UT-13', {
      'length300': at300,
      'length301': at301,
      'writes': b.writes.length,
    });
  });
  test('UT-14 Live status expiry boundary', () {
    final at60 = exampleLab(
      status: exampleStatus(
        at: exampleNow.subtract(const Duration(seconds: 60)),
      ),
    );
    final at61 = exampleLab(
      status: exampleStatus(
        at: exampleNow.subtract(const Duration(seconds: 61)),
      ),
    );
    expect(at60.online, isTrue);
    expect(at60.safety, isNotNull);
    expect(at61.online, isFalse);
    expect(at61.safety, isNull);
    observed('UT-14', {
      'age60Online': at60.online,
      'age61Online': at61.online,
      'age61Safety': at61.safety,
    });
  });
  test('UT-15 Unknown safety state', () {
    final results = <bool>[];
    for (final bad in <Object?>[
      null,
      'normal',
      {'state': 'fine'},
      {'state': 7},
    ]) {
      final parsed = LabStatus.fromMap({'safety': bad}, toDate: (v) => null);
      expect(parsed.safety, isNull);
      results.add(parsed.safety == null);
    }
    observed('UT-15', {'unknownResults': results});
  });
  test('UT-16 Timetable time formats', () {
    final result = TimetableCsv.parse(
      'Wednesday,2:30 PM,17:00,Networks,Dr Lee\n',
      room: 'Lab',
    );
    expect(result.problems, isEmpty);
    expect(result.count, 1);
    final row = result.schedule[2]!.single;
    expect(row.startTime, '2:30 PM');
    expect(row.endTime, '5:00 PM');
    observed('UT-16', {
      'count': result.count,
      'start': row.startTime,
      'end': row.endTime,
    });
  });
  test('UT-17 Timetable invalid time order', () {
    final result = TimetableCsv.parse(
      'Monday,11:00,11:00,A,B\n'
      'Monday,11:00,10:00,A,B\nMonday,09:00,10:00,Good class,B\n',
      room: 'Lab',
    );
    expect(result.count, 1);
    expect(result.problems, hasLength(2));
    expect(result.schedule[0]!.single.subject, 'Good class');
    observed('UT-17', {'count': result.count, 'problems': result.problems});
  });
  test('UT-18 AI minimum record count', () {
    final at29 = AlarmStats.from(readings(29));
    final at30 = AlarmStats.from(readings(30));
    expect(at29, isNull);
    expect(at30!.count, 30);
    observed('UT-18', {'records29': at29?.count, 'records30': at30.count});
  });
  test('UT-19 AI values kept within bounds', () {
    final stats = AlarmStats.from(readings(30))!;
    final low = AlarmAdvice.parse('{"riseMv":0,"levelMv":0,"heatC":0}', stats);
    final high = AlarmAdvice.parse(
      '{"riseMv":5000,"levelMv":9000,"heatC":99}',
      stats,
    );
    expect([low.riseMv, low.levelMv, low.heatC], [100, 900, 35]);
    expect([high.riseMv, high.levelMv, high.heatC], [1000, 2000, 50]);
    observed('UT-19', {
      'low': [low.riseMv, low.levelMv, low.heatC],
      'high': [high.riseMv, high.levelMv, high.heatC],
    });
  });
  test('UT-20 Malformed AI reply', () {
    final stats = AlarmStats.from(readings(30))!;
    expect(() => AlarmAdvice.parse('Not JSON', stats), throwsFormatException);
    expect(() => AlarmAdvice.parse('{bad}', stats), throwsFormatException);
    observed('UT-20', {
      'replies': ['Not JSON', '{bad}'],
      'exceptions': ['FormatException', 'FormatException'],
    });
  });
  test('UT-21 Calculated fallback advice', () {
    final advice = AlarmAdvice.fromStats(AlarmStats.from(readings(30))!);
    expect(advice.byAi, isFalse);
    expect([advice.riseMv, advice.levelMv, advice.heatC], [150, 1200, 45]);
    expect(advice.why, hasLength(3));
    observed('UT-21', {
      'byAi': advice.byAi,
      'values': [advice.riseMv, advice.levelMv, advice.heatC],
      'reasons': advice.why.length,
    });
  });
  test('UT-22 Report weighted average and missing samples', () {
    final totals = totalsOfDays(const [
      DayStat(
        date: '2026-11-23',
        occupied: 10,
        alarms: 1,
        tempSum: 50,
        tempCount: 2,
      ),
      DayStat(
        date: '2026-11-24',
        occupied: 20,
        alarms: 2,
        tempSum: 90,
        tempCount: 3,
      ),
    ]);
    expect(totals.avgTemp, 28);
    expect(totals.occupied, 30);
    expect(totals.alarms, 3);
    final missing = totalsOfDays(const [DayStat(date: '2026-11-25')]);
    expect(missing.avgTemp, isNull);
    observed('UT-22', {
      'avgTemp': totals.avgTemp,
      'occupied': totals.occupied,
      'alarms': totals.alarms,
      'missingAverage': missing.avgTemp,
    });
  });
}
