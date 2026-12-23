import 'dart:convert';
import 'dart:typed_data';

import 'package:excel/excel.dart';

import '../models/device_reading.dart';
import 'history_slots.dart';

/// History as files: a table of the hours shown (a row a minute) or of one
/// minute (a row a second), and the saved daily notes. CSV opens anywhere; Excel keeps numbers as numbers.
class HistoryExport {
  const HistoryExport._();

  static const readingsHeader = [
    'Time',
    'Temperature (C)',
    'Highest temperature (C)',
    'Humidity (%)',
    'Gas (mV)',
    'Highest gas (mV)',
    'Someone in',
    'Demo mode',
  ];

  /// One row per record, with its second.
  static List<List<Object?>> readingsRows(List<DeviceReading> readings) => [
    for (final r in readings)
      [
        clockOf(secondOf(r), seconds: true),
        _one(r.temperatureC),
        _one(r.hottestC),
        _one(r.humidityPercent),
        r.smokeMilliVolts,
        r.highestGasMv,
        r.radarPresent || r.pirMotion ? 'Yes' : 'No',
        r.demo ? 'Yes' : 'No',
      ],
  ];

  static const secondsHeader = [
    'Time',
    'Temperature (C)',
    'Humidity (%)',
    'Gas (mV)',
    'Someone in',
  ];

  /// One row a second, for the minute that starts at [from].
  static List<List<Object?>> secondsRows(
    List<DeviceReading> readings,
    int from,
  ) {
    final slots = [
      for (final m in HistoryMetric.values)
        slotsOf(samplesOf(readings, m), m, HistoryLevel.minute, from),
    ];
    return [
      for (var i = 0; i < 60; i++)
        [
          clockOf(from + i, seconds: true),
          _one(slots[0][i].value),
          _one(slots[1][i].value),
          slots[2][i].value?.round(),
          switch (slots[3][i].value) {
            null => null,
            final v => v > 0 ? 'Yes' : 'No',
          },
        ],
    ];
  }

  static double? _one(double? v) =>
      v == null ? null : double.parse(v.toStringAsFixed(1));

  static Uint8List csv(List<String> header, List<List<Object?>> rows) {
    String cell(Object? v) {
      final s = v?.toString() ?? '';
      return s.contains(',') || s.contains('"') || s.contains('\n')
          ? '"${s.replaceAll('"', '""')}"'
          : s;
    }

    final text = [
      header.map(cell).join(','),
      for (final r in rows) r.map(cell).join(','),
    ].join('\r\n');
    // With a byte-order mark, so Excel opens it as UTF-8.
    return Uint8List.fromList(utf8.encode('﻿$text\r\n'));
  }

  static Uint8List excel(
    String sheetName,
    List<String> header,
    List<List<Object?>> rows,
  ) {
    final book = Excel.createExcel();
    final first = book.getDefaultSheet()!;
    book.rename(first, sheetName);
    final sheet = book[sheetName];
    sheet.appendRow([for (final h in header) TextCellValue(h)]);
    for (final r in rows) {
      sheet.appendRow([
        for (final v in r)
          switch (v) {
            null => null,
            final int i => IntCellValue(i),
            final double d => DoubleCellValue(d),
            _ => TextCellValue(v.toString()),
          },
      ]);
    }
    return Uint8List.fromList(book.encode()!);
  }
}
