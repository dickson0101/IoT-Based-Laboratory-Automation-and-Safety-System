/// Which way a reading has moved over the last minute.
enum ReadingTrend { rising, falling, steady }

/// One set of readings sent by the ESP32-S3 controller.
///
/// The field names match the Firestore document the firmware writes at
/// `labs/{labId}/status/live`. A sensor that failed to read is sent as null,
/// so the app can keep showing the last good value instead of a false zero.
class DeviceReading {
  const DeviceReading({
    required this.temperatureC,
    required this.humidityPercent,
    required this.lightLux,
    required this.pirMotion,
    required this.radarPresent,
    required this.smokeMilliVolts,
    required this.recordedAt,
  });

  final double? temperatureC;
  final double? humidityPercent;
  final double? lightLux;

  /// The PIR saw movement at some point since the previous upload.
  final bool pirMotion;

  /// The mmWave radar senses a person, including one sitting still.
  final bool radarPresent;

  /// MQ-2 analogue output, already corrected for the resistor divider.
  final int smokeMilliVolts;

  final DateTime recordedAt;

  /// Reads the plain map Firestore returns. [recordedAt] is passed in already
  /// converted, so this model does not depend on the Firestore package.
  factory DeviceReading.fromMap(
    Map<String, dynamic> data, {
    required DateTime recordedAt,
  }) {
    double? number(String key) => (data[key] as num?)?.toDouble();
    return DeviceReading(
      temperatureC: number('temperatureC'),
      humidityPercent: number('humidityPercent'),
      lightLux: number('lightLux'),
      pirMotion: data['pirMotion'] == true,
      radarPresent: data['radarPresent'] == true,
      smokeMilliVolts: (data['smokeMilliVolts'] as num?)?.toInt() ?? 0,
      recordedAt: recordedAt,
    );
  }
}
