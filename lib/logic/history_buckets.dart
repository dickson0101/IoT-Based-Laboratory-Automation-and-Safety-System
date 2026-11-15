import '../models/device_reading.dart';

/// How far back the History page looks.
///
/// A record arrives once a minute, so "Today" is at most 1,440 records; a
/// longer range would use up the free Firestore read quota quickly.
enum HistoryRange {
  lastHour('Last hour'),
  today('Today');

  const HistoryRange(this.label);
  final String label;

  DateTime start(DateTime now) => switch (this) {
    HistoryRange.lastHour => now.subtract(const Duration(hours: 1)),
    HistoryRange.today => DateTime(now.year, now.month, now.day),
  };
}

/// Which reading the chart shows.
enum HistoryMetric {
  temperature('Temperature', ' °C'),
  humidity('Humidity', ' %'),
  light('Light', ' lux'),
  smoke('Smoke', ' mV'),
  occupancy('Occupancy', ' %');

  const HistoryMetric(this.label, this.unit);
  final String label;
  final String unit;

  /// The value one record gives, or null when that sensor failed to read.
  /// Occupancy is 100 when somebody was present and 0 when not, so a
  /// bucket's average is the share of the time the room was in use.
  double? valueOf(DeviceReading r) => switch (this) {
    HistoryMetric.temperature => r.temperatureC,
    HistoryMetric.humidity => r.humidityPercent,
    HistoryMetric.light => r.lightLux,
    HistoryMetric.smoke => r.smokeMilliVolts.toDouble(),
    HistoryMetric.occupancy => r.radarPresent || r.pirMotion ? 100 : 0,
  };
}

/// One bar on the History chart: the average over a stretch of time.
class HistoryBucket {
  const HistoryBucket(this.label, this.value);

  final String label;
  final double value;
}

/// Averages records into bars: 5-minute bars for the last hour, hourly bars
/// for today. Stretches with no records are left out rather than drawn as
/// zero, which would look like a real reading.
List<HistoryBucket> bucketReadings(
  List<DeviceReading> readings,
  HistoryRange range,
  HistoryMetric metric,
) {
  final groups = <int, List<double>>{};
  final labels = <int, String>{};
  for (final r in readings) {
    final value = metric.valueOf(r);
    if (value == null) continue;
    final t = r.recordedAt.toLocal();
    final (int key, String label) = switch (range) {
      HistoryRange.lastHour => (
        t.hour * 12 + t.minute ~/ 5,
        '${t.hour}:${(t.minute ~/ 5 * 5).toString().padLeft(2, '0')}',
      ),
      HistoryRange.today => (t.hour, '${t.hour.toString().padLeft(2, '0')}:00'),
    };
    (groups[key] ??= []).add(value);
    labels[key] = label;
  }
  final keys = groups.keys.toList()..sort();
  return [
    for (final k in keys)
      HistoryBucket(
        labels[k]!,
        groups[k]!.reduce((a, b) => a + b) / groups[k]!.length,
      ),
  ];
}
