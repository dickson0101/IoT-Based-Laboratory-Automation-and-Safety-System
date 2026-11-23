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
    test('records are averaged per hour for today', () {
      final buckets = bucketReadings(
        [
          record(DateTime(2026, 11, 8, 9, 10), temperature: 24),
          record(DateTime(2026, 11, 8, 9, 40), temperature: 26),
          record(DateTime(2026, 11, 8, 10, 5), temperature: 28),
        ],
        HistoryRange.today,
        HistoryMetric.temperature,
      );

      expect([for (final b in buckets) b.label], ['09:00', '10:00']);
      expect([for (final b in buckets) b.value], [25, 28]);
    });

    test('a failed reading is skipped, not counted as zero', () {
      final buckets = bucketReadings(
        [
          record(DateTime(2026, 11, 8, 9, 10), temperature: 24),
          record(DateTime(2026, 11, 8, 9, 20), temperature: null),
        ],
        HistoryRange.today,
        HistoryMetric.temperature,
      );

      expect(buckets.single.value, 24);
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
  });
}
