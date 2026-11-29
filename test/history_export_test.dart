import 'dart:convert';

import 'package:excel/excel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lab_monitoring_system/data/daily_insight_store.dart';
import 'package:lab_monitoring_system/logic/history_buckets.dart';
import 'package:lab_monitoring_system/logic/history_export.dart';
import 'package:lab_monitoring_system/models/device_reading.dart';
import 'package:lab_monitoring_system/state/lab_state.dart';
import 'package:lab_monitoring_system/widgets/daily_insight_card.dart';

import 'support/example_lab.dart';

DeviceReading at(int hour, int minute, {bool present = false}) => DeviceReading(
  temperatureC: 26,
  humidityPercent: 60,
  lightLux: 300,
  pirMotion: false,
  radarPresent: present,
  smokeMilliVolts: 550,
  recordedAt: DateTime(2026, 11, 28, hour, minute),
);

void main() {
  final buckets = bucketReadings(
    [at(9, 0, present: true), at(9, 1), at(11, 0)],
    HistoryRange.yesterday,
    HistoryMetric.temperature,
  );

  test('one row per hour, empty hours kept empty', () {
    final rows = HistoryExport.readingsRows(buckets);
    expect(rows, hasLength(24));
    expect(rows[9], ['09:00', 26.0, 60.0, 300.0, 550.0, 1, 2]);
    expect(rows[10], ['10:00', null, null, null, null, 0, 0]);
  });

  test('CSV has a header, quotes and a mark Excel understands', () {
    final bytes = HistoryExport.csv(
      ['A', 'B'],
      [
        ['x, y', 1],
      ],
    );
    expect(bytes.take(3), [0xEF, 0xBB, 0xBF]);
    final text = utf8.decode(bytes.sublist(3));
    expect(text.split(String.fromCharCodes([13, 10])).first, 'A,B');
    expect(text, contains('"x, y",1'));
  });

  test('Excel keeps numbers as numbers', () {
    final bytes = HistoryExport.excel(
      'Readings',
      HistoryExport.readingsHeader,
      HistoryExport.readingsRows(buckets),
    );
    final sheet = Excel.decodeBytes(bytes).tables['Readings']!;
    expect(sheet.rows.first.first?.value.toString(), 'Time');
    expect(sheet.rows[10][1]?.value, isNot(isA<TextCellValue>()));
    expect(sheet.rows[10][1]?.value.toString(), '26');
  });

  test('daily notes become rows with their numbers', () {
    final rows = HistoryExport.notesRows([
      const DailyInsight('Quiet.', {
        'classesToday': 2,
        'alarmsYesterday': 0,
      }, '2026-11-28'),
    ]);
    expect(rows.single.take(4), ['2026-11-28', 2, null, 0]);
    expect(rows.single.last, 'Quiet.');
  });

  testWidgets("today's note shows its numbers as tiles", (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: LabScope(
          state: exampleLab(),
          child: const Scaffold(
            body: DailyNoteView(
              text: 'Two classes today.',
              stats: {
                'classesToday': 2,
                'bookingsToday': 1,
                'alarmsYesterday': 1,
                'noShowsYesterday': 0,
                'openProblems': 3,
                'minutesOnlineYesterday': 720,
              },
            ),
          ),
        ),
      ),
    );
    expect(find.text('classes today'), findsOneWidget);
    expect(find.text('alarms yesterday'), findsOneWidget);
    expect(find.text('50%'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    expect(find.text('Two classes today.'), findsOneWidget);
  });
}
