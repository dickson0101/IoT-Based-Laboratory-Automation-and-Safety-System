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

ReportData weekSample() => reportFromDays(
  ReportPeriod.week,
  DateTime.utc(2026, 11, 23),
  exampleDayStats('2026-11-23', '2026-11-30', DateTime.utc(2026, 11, 29)),
  exampleDayStats('2026-11-16', '2026-11-23', DateTime.utc(2026, 11, 29)),
  DateTime.utc(2026, 11, 29),
);

ReportData daySample() => reportFromReadings(
  ReportPeriod.day,
  'Mon 23 Nov 2026',
  exampleReadings(DateTime.utc(2026, 11, 23)),
  const [],
  lightSlots: const {1},
  coolingSlots: const {3},
  spanMinutes: 1440,
);

void main() {
  test('each day of the week has its temperature, the hottest named', () {
    final r = reportFromDays(
      ReportPeriod.week,
      DateTime.utc(2026, 11, 23),
      exampleDayStats('2026-11-23', '2026-11-30', DateTime.utc(2026, 11, 25)),
      const [],
      DateTime.utc(2026, 11, 25),
    );
    expect(r.temps.length, 7);
    expect(r.temps[0], closeTo(25.5 + 3 * 0.6, 0.001)); // 23 Nov
    expect(r.temps[3], isNull); // Thursday has not come yet
    expect(r.hottest, 'Highest 30.4 °C, Tue');
    expect(r.tempMeaning, 'Average temperature each day');
  });

  test('a day has its temperature hour by hour', () {
    final r = reportFromReadings(
      ReportPeriod.day,
      'Mon 23 Nov 2026',
      exampleReadings(DateTime.utc(2026, 11, 23)),
      const [],
      lightSlots: const {1},
      coolingSlots: const {3},
      spanMinutes: 1440,
    );
    expect(r.temps[6], isNull);
    expect(r.temps[7], closeTo(24.2, 0.3));
    expect(r.hottest, startsWith('Highest 28'));
  });

  for (final (name, make) in [
    ('week', () => weekSample()),
    ('day', () => daySample()),
  ]) {
    testWidgets('the $name slide fits with its temperature', (tester) async {
      tester.view.physicalSize = const Size(915, 412);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        LabScope(
          state: exampleLab(),
          child: MaterialApp(home: ReportScreen(preview: make())),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Slide view and save picture'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Slide view and save picture'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Average temperature'), findsOneWidget);
      // A picture: nothing in it says to tap.
      expect(find.text('Tap a bar to see its numbers'), findsNothing);
      expect(find.text('What do the colours mean?'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a day shows every reading, as History did', (tester) async {
    tester.view.physicalSize = const Size(412, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final day = DateTime.utc(2026, 11, 23);
    await tester.pumpWidget(
      LabScope(
        state: exampleLab(),
        child: MaterialApp(
          home: ReportScreen(
            preview: daySample(),
            previewReadings: exampleReadings(day),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Every reading'), findsOneWidget);
    expect(find.text('Humidity'), findsOneWidget);
    expect(find.byTooltip('Download'), findsOneWidget);
    // Shorter than History was: no "In short" list under it.
    expect(find.textContaining('In short'), findsNothing);
  });

  testWidgets('a week has no minute readings, only its days', (tester) async {
    tester.view.physicalSize = const Size(412, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      LabScope(
        state: exampleLab(),
        child: MaterialApp(home: ReportScreen(preview: weekSample())),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Average temperature each day'), findsOneWidget);
    expect(find.text('Every reading'), findsNothing);
  });

  test('a week: days as buckets, now against the week before', () {
    final r = sampleReport();
    expect(r.title, '23 Nov to 29 Nov 2026');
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

  testWidgets('the report shows four numbers and two charts', (tester) async {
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
    expect(find.text('23 Nov to 29 Nov 2026'), findsOneWidget);
    expect(find.text('Room in use'), findsOneWidget);
    expect(find.text('7.0 h'), findsOneWidget);
    expect(find.text('600%'), findsOneWidget);
    expect(find.byIcon(Icons.arrow_upward), findsWidgets);
    expect(find.text('Avg temp'), findsOneWidget);
    expect(find.text('Lights on'), findsOneWidget);
    expect(find.textContaining('board online'), findsOneWidget);
    expect(find.text('Hours in use'), findsOneWidget);
    expect(find.text('Average temperature each day'), findsOneWidget);
    // No ring repeating the numbers.
    expect(find.textContaining('What the ring means'), findsNothing);
    expect(find.text('Slide view and save picture'), findsOneWidget);
    // Every period fits, the dates can be picked, and the bars are explained.
    expect(find.text('Year'), findsOneWidget);
    expect(find.text('Hour'), findsNothing);
    expect(find.text('Pick a date'), findsOneWidget);
  });

  test('the side of a chart counts in round steps', () {
    expect(niceStep(3.8), 1);
    expect(niceStep(5), 2);
    expect(niceStep(0.4), 0.1);
    expect(niceStep(12), 5);
    expect(niceStep(0), 0.25);
  });

  test('titles say the whole span', () {
    final monday = DateTime.utc(2026, 11, 30);
    expect(periodTitle(ReportPeriod.week, monday), '30 Nov to 6 Dec 2026');
    expect(periodTitle(ReportPeriod.day, monday), 'Mon 30 Nov 2026');
    expect(periodNames(ReportPeriod.day, monday), ('Mon 30 Nov', 'Sun 29 Nov'));
    expect(periodNames(ReportPeriod.week, monday), (
      '30 Nov to 6 Dec',
      '23 Nov to 29 Nov',
    ));
    expect(hourName(0), '0:00');
    expect(hourName(13), '13:00');
  });

  test('the busiest bar in one sentence, with the one before', () {
    final r = ReportData(
      period: ReportPeriod.day,
      title: 'Mon 30 Nov 2026',
      labels: [for (var h = 0; h < 24; h++) hourName(h)],
      current: [45, 6, ...List.filled(22, 0)],
      previous: [53, 28, ...List.filled(22, 0)],
      now: const ReportTotals(),
      before: const ReportTotals(),
      spanMinutes: 1440,
      nowName: 'Mon 30 Nov',
      beforeName: 'Sun 29 Nov',
    );
    expect(r.busiest, 'Busiest: 0:00 to 1:00, 45 min (Sun 29 Nov: 53 min)');
    expect(ReportPeriod.values.map((p) => p.label), [
      'Day',
      'Week',
      'Month',
      'Year',
    ]);
  });
}
