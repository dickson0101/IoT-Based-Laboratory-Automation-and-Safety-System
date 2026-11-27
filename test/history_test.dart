import 'package:flutter_test/flutter_test.dart';
import 'package:lab_monitoring_system/logic/history_buckets.dart';
import 'package:lab_monitoring_system/models/device_reading.dart';

DeviceReading record(
  DateTime at, {
  double? temperature = 25,
  bool present = false,
}) => DeviceReading(
  temperatureC: temperature,
  humidityPercent: 60,
  lightLux: 200,
  pirMotion: false,
  radarPresent: present,
  smokeMilliVolts: 150,
  recordedAt: at,
);

void main() {
  group('History buckets', () {
    test('today has one bar an hour, empty where nothing was recorded', () {
      final buckets = bucketReadings(
        [
          record(DateTime(2026, 11, 8, 9, 10), temperature: 24),
          record(DateTime(2026, 11, 8, 9, 40), temperature: 26),
          record(DateTime(2026, 11, 8, 11, 5), temperature: 28),
        ],
        HistoryRange.today,
        HistoryMetric.temperature,
        now: DateTime(2026, 11, 8, 11, 30),
      );

      expect(buckets.length, 12);
      expect(buckets[9].label, '09:00');
      expect(buckets[9].value, 25);
      expect(buckets[10].value, isNull);
      expect(buckets[11].value, 28);
      expect(buckets.first.value, isNull);
    });

    test('a chosen day has all 24 hours', () {
      final buckets = bucketReadings(
        [record(DateTime(2026, 11, 3, 14, 10), temperature: 27)],
        HistoryRange.day,
        HistoryMetric.temperature,
        now: DateTime(2026, 11, 8, 11, 30),
      );

      expect(buckets.length, 24);
      expect(buckets.last.label, '23:00');
      expect([for (final b in buckets) ?b.value], [27]);
    });

    test('a failed reading is skipped, not counted as zero', () {
      final buckets = bucketReadings(
        [
          record(DateTime(2026, 11, 8, 9, 10), temperature: 24),
          record(DateTime(2026, 11, 8, 9, 20), temperature: null),
        ],
        HistoryRange.yesterday,
        HistoryMetric.temperature,
      );

      expect(buckets[9].value, 24);
    });

    test('occupancy is the share of the time somebody was present', () {
      final buckets = bucketReadings(
        [
          record(DateTime(2026, 11, 8, 9, 1), present: true),
          record(DateTime(2026, 11, 8, 9, 2), present: true),
          record(DateTime(2026, 11, 8, 9, 3)),
          record(DateTime(2026, 11, 8, 9, 4)),
        ],
        HistoryRange.lastHour,
        HistoryMetric.occupancy,
      );

      expect(buckets.single.label, '9:00');
      expect(buckets.single.value, 50);
    });

    test('yesterday is the whole previous day, ending at midnight', () {
      final now = DateTime(2026, 11, 28, 9, 30);
      expect(HistoryRange.yesterday.start(now), DateTime(2026, 11, 27));
      expect(HistoryRange.yesterday.end(now), DateTime(2026, 11, 28));
      expect(HistoryRange.today.end(now), isNull);
    });

    test('a chosen day runs from its midnight to the next', () {
      final now = DateTime(2026, 11, 28, 9, 30);
      final day = DateTime(2026, 3, 5);
      expect(HistoryRange.day.start(now, chosen: day), DateTime(2026, 3, 5));
      expect(HistoryRange.day.end(now, chosen: day), DateTime(2026, 3, 6));
    });
  });
}
