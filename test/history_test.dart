import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lab_monitoring_system/logic/history_slots.dart';
import 'package:lab_monitoring_system/logic/lab_time.dart';
import 'package:lab_monitoring_system/logic/report.dart';
import 'package:lab_monitoring_system/models/device_reading.dart';
import 'package:lab_monitoring_system/screens/readings_section.dart';
import 'package:lab_monitoring_system/state/lab_state.dart';
import 'package:lab_monitoring_system/widgets/slot_chart.dart';
import 'package:lab_monitoring_system/widgets/ui_kit.dart';

import 'support/example_lab.dart';

const day = '2026-12-21';

/// One old record: a single reading for its minute.
DeviceReading single(
  int hour,
  int minute, {
  double? temperature = 22,
  double? top,
  bool demo = false,
}) => DeviceReading(
  temperatureC: temperature,
  temperatureMaxC: top,
  humidityPercent: 60,
  lightLux: null,
  pirMotion: false,
  radarPresent: false,
  smokeMilliVolts: 600,
  recordedAt: LabTime.moment(day, hour * 60 + minute),
  demo: demo,
);

/// One new record, written [late] seconds into the next minute as the board
/// does, with [hot] seconds of a heat test and a person for 30 seconds.
DeviceReading packed(
  int hour,
  int minute, {
  Set<int> hot = const {},
  int late = 0,
}) {
  final from = LabTime.moment(
    day,
    hour * 60 + minute,
  ).add(Duration(seconds: late));
  return DeviceReading(
    temperatureC: 22,
    temperatureMaxC: hot.isEmpty ? 22 : 35.4,
    humidityPercent: 60,
    lightLux: null,
    pirMotion: false,
    radarPresent: true,
    smokeMilliVolts: 600,
    recordedAt: from.add(const Duration(seconds: 59)),
    secondsFrom: from.millisecondsSinceEpoch ~/ 1000,
    temperatureSeconds: [
      for (var s = 0; s < 60; s++) hot.contains(s) ? '35.4' : '22.0',
    ].join(','),
    humiditySeconds: List.filled(60, '60').join(','),
    smokeSeconds: [for (var s = 0; s < 60; s++) s < 10 ? '' : '600'].join(','),
    presentSeconds: '${'1' * 30}${'0' * 30}',
  );
}

const temperature = HistoryMetric.temperature;

Future<void> show(
  WidgetTester tester,
  List<DeviceReading> readings, {
  double width = 412,
}) async {
  tester.view.physicalSize = Size(width, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    LabScope(
      state: exampleLab(),
      child: MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [
              ReadingsSection(
                readings: readings,
                day: DateTime.utc(2026, 12, 21),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// Taps bar [i] of the chart.
Future<void> tapBar(WidgetTester tester, int i, int of) async {
  final chart = tester.getRect(find.byType(SlotChart));
  final plot = chart.width - 44;
  await tester.tapAt(
    Offset(chart.left + 44 + plot * (i + 0.5) / of, chart.top + 120),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('A day, its hours, minutes and seconds', () {
    final readings = [
      for (var m = 0; m < 60; m++) packed(14, m, hot: m == 20 ? {7, 8} : {}),
    ];
    final samples = samplesOf(readings, temperature);

    test('two seconds of a peak show at every level', () {
      expect(samples, hasLength(3600));
      final hours = slotsOf(samples, temperature, HistoryLevel.day, 0);
      expect(hours, hasLength(24));
      expect(hours[14].value, 35.4);
      expect(hours[13].value, isNull);
      final minutes = slotsOf(
        samples,
        temperature,
        HistoryLevel.hour,
        14 * 3600,
      );
      expect(minutes[20].value, 35.4);
      expect(minutes[19].value, 22);
      final seconds = slotsOf(
        samples,
        temperature,
        HistoryLevel.minute,
        minutes[20].start,
      );
      expect(
        [
          for (final (i, s) in seconds.indexed)
            if (s.value! > 30) i,
        ],
        [7, 8],
      );
    });

    test('a second belongs to its own minute, not to its record', () {
      // Written from 14:20:40 to 14:21:39, hot 30 seconds in: 14:21:10.
      final late = samplesOf([
        packed(14, 20, hot: {30}, late: 40),
      ], temperature);
      final minutes = slotsOf(late, temperature, HistoryLevel.hour, 14 * 3600);
      expect(minutes[20].value, 22);
      expect(minutes[21].value, 35.4);
    });

    test('what was not measured is empty, never zero', () {
      final gas = slotsOf(
        samplesOf(readings, HistoryMetric.smoke),
        HistoryMetric.smoke,
        HistoryLevel.minute,
        14 * 3600,
      );
      expect(gas[9].value, isNull);
      expect(gas[10].value, 600);
      expect(
        samplesOf([single(9, 0, temperature: null)], temperature),
        isEmpty,
      );
    });

    test('an older record gives its one reading', () {
      final old = samplesOf([single(9, 5, top: 24)], temperature);
      expect(old.single, (at: 9 * 3600 + 300, value: 24.0));
    });

    test('occupancy over a day is minutes in each hour', () {
      final all = samplesOf(readings, HistoryMetric.occupancy);
      final hours = slotsOf(all, HistoryMetric.occupancy, HistoryLevel.day, 0);
      expect(hours[14].value, 60);
      final seconds = slotsOf(
        all,
        HistoryMetric.occupancy,
        HistoryLevel.minute,
        14 * 3600,
      );
      expect((seconds[29].value, seconds[30].value), (1, 0));
    });

    test('the report shows that peak too', () {
      final r = reportFromReadings(
        ReportPeriod.day,
        'A day',
        [single(9, 0), single(9, 1, top: 35.4)],
        const [],
        lightSlots: const {},
        coolingSlots: const {},
        spanMinutes: 1440,
      );
      expect((r.now.maxTemp, r.tempTops[9], r.temps[9]), (35.4, 35.4, 22));
    });
  });

  test('the value axis has round numbers around the readings', () {
    expect(ValueScale.of(20.8, 35.4, 4).ticks, [20, 25, 30, 35, 40]);
    final steady = ValueScale.of(22.0, 22.2, 4);
    expect(steady.top - steady.bottom, greaterThanOrEqualTo(4));
    expect(ValueScale.of(0, 0, 200).bottom, 0);
  });

  for (final width in [320.0, 412.0]) {
    testWidgets('tap an hour, a minute, then back up ($width)', (tester) async {
      await show(tester, [
        for (var h = 13; h < 16; h++)
          for (var m = 0; m < 60; m++)
            packed(h, m, hot: h == 14 && m == 20 ? {7, 8} : {}),
      ], width: width);
      expect(find.text('Highest, 14:20'), findsOneWidget);
      expect(find.text('0:00'), findsOneWidget); // all 24 hours are there
      expect(find.text('24:00'), findsOneWidget);

      await tapBar(tester, 14, 24);
      expect(find.text('Tap a minute to see its seconds.'), findsOneWidget);
      expect(find.text('14:30'), findsOneWidget);

      await tapBar(tester, 20, 60);
      expect(find.text('Highest, 14:20:07'), findsOneWidget);
      expect(find.text('Tap or slide to read any second.'), findsOneWidget);
      await tapBar(tester, 30, 60);
      expect(find.text('14:20:30  22.0 °C'), findsOneWidget);

      await tester.tap(find.byTooltip('Later minute'));
      await tester.pumpAndSettle();
      expect(find.text('The same all through'), findsOneWidget);

      // The phone's own Back goes up one level at a time.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Tap a minute to see its seconds.'), findsOneWidget);
      await tester.tap(find.text('Whole day'));
      await tester.pumpAndSettle();
      expect(find.text('Tap an hour to see its minutes.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the highest opens its own minute', (tester) async {
    await show(tester, [
      for (var m = 0; m < 60; m++) packed(14, m, hot: m == 20 ? {7} : {}),
    ]);
    await tester.tap(find.text('35.4 °C').first);
    await tester.pumpAndSettle();
    expect(find.text('Highest, 14:20:07'), findsOneWidget);
  });

  testWidgets('every sensor opens at every level', (tester) async {
    await show(tester, [for (var m = 0; m < 60; m++) packed(14, m)]);
    for (final m in HistoryMetric.values) {
      await tester.tap(find.widgetWithText(PillTab, m.label));
      await tester.pumpAndSettle();
      await tapBar(tester, 14, 24);
      await tapBar(tester, 20, 60);
      expect(find.byType(SlotChart), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Whole day'));
      await tester.pumpAndSettle();
    }
  });

  testWidgets('an old minute says it has one reading', (tester) async {
    await show(tester, [
      single(9, 0),
      single(9, 1, temperature: 35.4, demo: true),
    ]);
    expect(find.textContaining('1 min in demo mode'), findsOneWidget);
    await tester.tap(find.text('35.4 °C').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('This minute has one reading'), findsOneWidget);
  });
}
