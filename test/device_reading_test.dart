import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lab_monitoring_system/logic/decision_engine.dart';
import 'package:lab_monitoring_system/models/device_reading.dart';
import 'package:lab_monitoring_system/state/lab_state.dart';

void main() {
  final start = DateTime(2026, 11, 2, 10);

  DeviceReading reading({
    double? temperature = 23.3,
    bool motion = false,
    bool present = false,
    int smoke = 120,
    DateTime? at,
  }) => DeviceReading.fromMap({
    'temperatureC': temperature,
    'humidityPercent': 57,
    'lightLux': 188.3,
    'pirMotion': motion,
    'radarPresent': present,
    'smokeMilliVolts': smoke,
  }, recordedAt: at ?? start);

  group('LabState.applyDeviceReading', () {
    test('copies the sensor values onto the dashboard state', () {
      final lab = LabState();

      lab.applyDeviceReading(reading());

      expect(lab.temperatureC, 23.3);
      expect(lab.humidityPercent, 57);
      expect(lab.lightLux, 188);
      expect(lab.liveUpdatedAt, start);
    });

    test('keeps the last temperature when the sensor read fails', () {
      final lab = LabState();
      lab.applyDeviceReading(reading(temperature: 25));

      lab.applyDeviceReading(reading(temperature: null));

      expect(lab.temperatureC, 25);
    });

    test('radar alone means someone is sitting still', () {
      final lab = LabState();

      lab.applyDeviceReading(reading(present: true));

      expect(lab.occupancy, OccupancyState.occupiedStill);
    });

    test('counts how long the room has been empty', () {
      final lab = LabState();
      lab.applyDeviceReading(reading(present: true));
      lab.applyDeviceReading(
        reading(at: start.add(const Duration(minutes: 1))),
      );

      lab.applyDeviceReading(
        reading(at: start.add(const Duration(minutes: 13))),
      );

      expect(lab.occupancy, OccupancyState.empty);
      expect(lab.minutesEmpty, 12);
    });

    test('a fresh camera photo makes the camera live; an old one does not', () {
      final lab = LabState();
      final jpeg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xD9]);

      lab.applyCameraSnapshot(
        jpeg,
        capturedAt: DateTime.now(),
        width: 640,
        height: 480,
      );
      expect(lab.cameras.single.snapshot, jpeg);
      expect(lab.cameras.single.isLive, isTrue);
      expect(lab.cameras.single.resolution, '640 x 480');

      lab.applyCameraSnapshot(
        jpeg,
        capturedAt: DateTime.now().subtract(const Duration(minutes: 5)),
        width: 640,
        height: 480,
      );
      expect(lab.cameras.single.isLive, isFalse);
      expect(lab.cameras.single.lastFrame, '5 min ago');
    });

    test('a reading says it is rising once there is a minute of history', () {
      final lab = LabState();
      double? temperature(DeviceReading r) => r.temperatureC;

      lab.applyDeviceReading(reading(temperature: 23.0));
      lab.applyDeviceReading(reading(temperature: 23.4));
      // Two uploads are not enough to call a direction.
      expect(lab.trendOf(temperature, deadband: 0.3), isNull);

      lab.applyDeviceReading(reading(temperature: 23.8));
      expect(lab.trendOf(temperature, deadband: 0.3), ReadingTrend.rising);

      // Small wobbles inside the deadband are steady, not a trend.
      final calm = LabState();
      for (final t in [23.0, 23.1, 23.0]) {
        calm.applyDeviceReading(reading(temperature: t));
      }
      expect(calm.trendOf(temperature, deadband: 0.3), ReadingTrend.steady);
    });

    test('a high MQ-2 voltage raises smoke, and clean air clears it', () {
      final lab = LabState();
      lab.applyDeviceReading(reading());
      expect(lab.smokeDetected, isFalse);

      lab.applyDeviceReading(reading(smoke: LabState.smokeAlarmMilliVolts));
      expect(lab.smokeDetected, isTrue);

      lab.applyDeviceReading(reading());
      expect(lab.smokeDetected, isFalse);
    });
  });
}
