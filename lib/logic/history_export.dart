import 'dart:convert';
import 'dart:typed_data';

import 'package:excel/excel.dart';

import '../data/daily_insight_store.dart';
import 'history_buckets.dart';

/// History as files: a table of the chosen range (one row per bar), and the
/// saved daily notes. CSV opens anywhere; Excel keeps numbers as numbers.
class HistoryExport {
  const HistoryExport._();

  static const readingsHeader = [
    'Time',
    'Temperature (C)',
    'Humidity (%)',
    'Light (lux)',
    'Smoke (mV)',
    'Someone in (min)',
    'Minutes recorded',
  ];

  static const notesHeader = [
    'Date',
    'Classes',
    'Bookings',
    'Alarms the day before',
    'No-shows the day before',
    'Problems open',
    'Board online the day before (min)',
    'Note',
  ];

  /// One row per bar; an hour without records keeps its row, empty.
  static List<List<Object?>> readingsRows(List<HistoryBucket> buckets) {
    double? average(Iterable<double?> values) {
      final v = [for (final x in values) ?x];
      if (v.isEmpty) return null;
      return double.parse(
        (v.reduce((a, b) => a + b) / v.length).toStringAsFixed(1),
      );
    }

    return [
      for (final b in buckets)
        [
          b.label,
          average(b.records.map((r) => r.temperatureC)),
          average(b.records.map((r) => r.humidityPercent)),
          average(b.records.map((r) => r.lightLux)),
          average(b.records.map((r) => r.smokeMilliVolts.toDouble())),
          b.records.where((r) => r.radarPresent || r.pirMotion).length,
          b.records.length,
        ],
    ];
  }

  static List<List<Object?>> notesRows(List<DailyInsight> notes) => [
    for (final n in notes)
      [
        n.day,
        n.stats['classesToday'],
        n.stats['bookingsToday'],
        n.stats['alarmsYesterday'],
        n.stats['noShowsYesterday'],
        n.stats['openProblems'],
        n.stats['minutesOnlineYesterday'],
        n.text,
      ],
  ];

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
