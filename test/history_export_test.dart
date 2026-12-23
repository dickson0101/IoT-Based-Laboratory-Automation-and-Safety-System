import 'dart:convert';

import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lab_monitoring_system/logic/history_export.dart';
import 'package:lab_monitoring_system/logic/lab_time.dart';
import 'package:lab_monitoring_system/models/device_reading.dart';

DeviceReading at(int hour, int minute, {bool present = false}) => DeviceReading(
  temperatureC: 26,
  temperatureMaxC: 35.4,
  humidityPercent: 60,
  lightLux: 300,
  pirMotion: false,
  radarPresent: present,
  smokeMilliVolts: 550,
  recordedAt: LabTime.moment('2026-11-28', hour * 60 + minute),
);

void main() {
  final readings = [at(9, 0, present: true), at(9, 1), at(11, 0)];

  test('one row per minute record, with the highest of that minute', () {
    final rows = HistoryExport.readingsRows(readings);
    expect(rows, hasLength(3));
    expect(rows[0], ['9:00:00', 26.0, 35.4, 60.0, 550, 550, 'Yes', 'No']);
    expect(rows[0], hasLength(HistoryExport.readingsHeader.length));
    expect(rows[2].first, '11:00:00');
  });

  test('one row per second of a minute', () {
    final start = LabTime.moment('2026-11-28', 9 * 60);
    final rows = HistoryExport.secondsRows([
      DeviceReading(
        temperatureC: 26,
        humidityPercent: 60,
        lightLux: null,
        pirMotion: false,
        radarPresent: false,
        smokeMilliVolts: 550,
        recordedAt: start.add(const Duration(seconds: 2)),
        secondsFrom: start.millisecondsSinceEpoch ~/ 1000,
        temperatureSeconds: '26.0,35.4,26.1',
        humiditySeconds: '60,60,61',
        smokeSeconds: ',1310,700',
        presentSeconds: '01-',
      ),
    ], 9 * 3600);
    expect(rows, hasLength(60));
    expect(rows[0], ['9:00:00', 26.0, 60.0, null, 'No']);
    expect(rows[1], ['9:00:01', 35.4, 60.0, 1310, 'Yes']);
    expect(rows[2], ['9:00:02', 26.1, 61.0, 700, null]);
    expect(rows[3], ['9:00:03', null, null, null, null]);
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
      HistoryExport.readingsRows(readings),
    );
    final sheet = Excel.decodeBytes(bytes).tables['Readings']!;
    expect(sheet.rows.first.first?.value.toString(), 'Time');
    expect(sheet.rows[1][1]?.value, isNot(isA<TextCellValue>()));
    expect(sheet.rows[1][1]?.value.toString(), '26');
  });
}
