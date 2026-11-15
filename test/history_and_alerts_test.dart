import 'package:flutter_test/flutter_test.dart';
import 'package:lab_monitoring_system/logic/history_buckets.dart';
import 'package:lab_monitoring_system/models/device_reading.dart';
import 'package:lab_monitoring_system/models/lab_models.dart';
import 'package:lab_monitoring_system/state/lab_state.dart';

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

  group('Temperature alerts', () {
    LabState labWithoutDemoAlerts() => LabState()..syncAlerts([]);

    List<AlertItem> open(LabState lab) => [
      for (final a in lab.alerts)
        if (a.category == AlertCategory.temperature && !a.resolved) a,
    ];

    test('a warm room only switches cooling on, it raises no alert', () {
      final lab = labWithoutDemoAlerts();

      lab.applyDeviceReading(
        record(DateTime.now(), temperature: lab.warningTemperature + 2),
      );

      expect(open(lab), isEmpty);
    });

    test('passing the danger level raises one red alert', () {
      final lab = labWithoutDemoAlerts();
      final hot = lab.criticalTemperature + 1;

      lab.applyDeviceReading(record(DateTime.now(), temperature: hot));
      lab.applyDeviceReading(record(DateTime.now(), temperature: hot));

      expect(open(lab), hasLength(1));
      expect(open(lab).single.level, StatusLevel.critical);
      expect(open(lab).single.createdAt, isNotNull);
    });

    test('cooling two degrees below the danger level resolves it', () {
      final lab = labWithoutDemoAlerts();
      lab.applyDeviceReading(
        record(DateTime.now(), temperature: lab.criticalTemperature + 1),
      );

      // Just under the line is not enough, so it does not flicker.
      lab.applyDeviceReading(
        record(DateTime.now(), temperature: lab.criticalTemperature - 1),
      );
      expect(open(lab), hasLength(1));

      lab.applyDeviceReading(
        record(DateTime.now(), temperature: lab.criticalTemperature - 3),
      );
      expect(open(lab), isEmpty);
    });

    test('syncing from the cloud drops the demo alerts', () {
      final lab = LabState();
      expect(lab.alerts.where((a) => a.createdAt == null), isNotEmpty);

      lab.syncAlerts([]);

      expect(lab.alerts, isEmpty);
      expect(lab.smokeDetected, isFalse);
    });
  });
}
