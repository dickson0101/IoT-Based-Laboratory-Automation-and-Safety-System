import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lab_monitoring_system/logic/report.dart';
import 'package:lab_monitoring_system/screens/report_screen.dart';
import 'package:lab_monitoring_system/state/lab_state.dart';

import 'support/example_lab.dart';

DayStat day(
  String date, {
  int minutes = 600,
  int occupied = 120,
  int alarms = 0,
}) => DayStat(
  date: date,
  minutes: minutes,
  occupied: occupied,
  lights: 100,
  cooling: 60,
  alarms: alarms,
  tempSum: 26.0 * minutes,
  tempCount: minutes,
  tempMax: 29,
);

ReportData sampleReport() => reportFromDays(
  ReportPeriod.week,
  DateTime.utc(2026, 11, 25),
  [day('2026-11-23'), day('2026-11-24', occupied: 300, alarms: 1)],
  [day('2026-11-16', occupied: 60)],
  DateTime.utc(2026, 11, 25),
);

void main() {
  test('a week: days as buckets, now against the week before', () {
    final r = sampleReport();
    expect(r.title, 'Week of 23 Nov');
    expect(r.labels.first, 'Mon');
    expect(r.current[0], 2); // 120 min
    expect(r.current[1], 5); // 300 min
    expect(r.previous[0], 1);
    expect(r.now.occupied, 420);
    expect(r.now.alarms, 1);
    expect(r.now.avgTemp, 26);
    expect(r.spanMinutes, 3 * 1440); // Monday to Wednesday so far
    expect(ReportData.change(r.now.occupied, r.before.occupied), 600);
  });

  test('months and years bucket by week and by month', () {
    final m = reportFromDays(
      ReportPeriod.month,
      DateTime.utc(2026, 11, 10),
      [day('2026-11-01'), day('2026-11-15')],
      const [],
      DateTime.utc(2026, 11, 30),
    );
    expect(m.labels, ['W1', 'W2', 'W3', 'W4', 'W5']);
    expect(m.current[0], 2);
    expect(m.current[2], 2);
    final y = reportFromDays(
      ReportPeriod.year,
      DateTime.utc(2026, 5, 1),
      [day('2026-11-01')],
      const [],
      DateTime.utc(2026, 11, 30),
    );
    expect(y.labels.length, 12);
    expect(y.current[10], 2);
    expect(ReportData.change(1, 0), isNull);
  });

  test('daily numbers are read as the board stores them', () {
    final d = DayStat.fromMap({
      'date': '2026-11-30',
      'minutes': 10,
      'occupiedMinutes': 4,
      'tempSum': 260.5,
      'tempCount': 10,
      'tempMax': 27,
    });
    expect(d.occupied, 4);
    expect(d.tempMax, 27.0);
    expect(totalsOfDays([d]).avgTemp, closeTo(26.05, 0.001));
  });

  testWidgets('the report shows numbers, comparison and ring', (tester) async {
    tester.view.physicalSize = const Size(412, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      LabScope(
        state: exampleLab(),
        child: MaterialApp(home: ReportScreen(preview: sampleReport())),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Week of 23 Nov'), findsOneWidget);
    expect(find.text('Room in use'), findsOneWidget);
    expect(find.text('7.0 h'), findsOneWidget);
    expect(find.text('▲ 600%'), findsOneWidget);
    expect(find.text('Board online'), findsOneWidget);
    expect(find.text('Slide view and save picture'), findsOneWidget);
  });
}
