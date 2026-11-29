import '../models/device_reading.dart';

/// How far back the History page looks. One chart is never longer than a
/// day, so its bars stay readable; any earlier day can be chosen.
///
/// A record arrives once a minute, so a day is at most 1,440 reads of the
/// free 50,000 a day.
enum HistoryRange {
  lastHour('Last hour'),
  today('Today'),
  yesterday('Yesterday'),
  day('Choose a day');

  const HistoryRange(this.label);
  final String label;

  /// Where the range starts. [chosen] is the day for [HistoryRange.day].
  DateTime start(DateTime now, {DateTime? chosen}) {
    final midnight = DateTime(now.year, now.month, now.day);
    return switch (this) {
      HistoryRange.lastHour => now.subtract(const Duration(hours: 1)),
      HistoryRange.today => midnight,
      HistoryRange.yesterday => DateTime(now.year, now.month, now.day - 1),
      HistoryRange.day => DateTime(
        (chosen ?? now).year,
        (chosen ?? now).month,
        (chosen ?? now).day,
      ),
    };
  }

  /// Where the range stops; null is now.
  DateTime? end(DateTime now, {DateTime? chosen}) => switch (this) {
    HistoryRange.yesterday => DateTime(now.year, now.month, now.day),
    HistoryRange.day => DateTime(
      (chosen ?? now).year,
      (chosen ?? now).month,
      (chosen ?? now).day + 1,
    ),
    _ => null,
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
  const HistoryBucket(this.label, this.value, [this.records = const []]);

  final String label;

  /// Null leaves the slot empty: no records then.
  final double? value;

  /// The minute records in this stretch, for its details.
  final List<DeviceReading> records;
}

/// Averages records into bars: 5-minute bars for the last hour, and one bar
/// for every hour of a day. An hour without records keeps its place, empty,
/// so a gap shows as a gap and never as a zero reading. Today stops at the
/// hour of [now].
List<HistoryBucket> bucketReadings(
  List<DeviceReading> readings,
  HistoryRange range,
  HistoryMetric metric, {
  DateTime? now,
}) {
  final groups = <int, List<double>>{};
  final labels = <int, String>{};
  final kept = <int, List<DeviceReading>>{};
  for (final r in readings) {
    final t = r.recordedAt.toLocal();
    final slot = range == HistoryRange.lastHour
        ? t.hour * 12 + t.minute ~/ 5
        : t.hour;
    (kept[slot] ??= []).add(r);
    final value = metric.valueOf(r);
    if (value == null) continue;
    final (int key, String label) = range == HistoryRange.lastHour
        ? (
            t.hour * 12 + t.minute ~/ 5,
            '${t.hour}:${(t.minute ~/ 5 * 5).toString().padLeft(2, '0')}',
          )
        : (t.hour, _hour(t.hour));
    (groups[key] ??= []).add(value);
    labels[key] = label;
  }
  double average(List<double> v) => v.reduce((a, b) => a + b) / v.length;

  if (range == HistoryRange.lastHour) {
    final keys = groups.keys.toList()..sort();
    return [
      for (final k in keys)
        HistoryBucket(labels[k]!, average(groups[k]!), kept[k] ?? const []),
    ];
  }
  final last = range == HistoryRange.today && now != null ? now.hour : 23;
  return [
    for (var h = 0; h <= last; h++)
      HistoryBucket(_hour(h), switch (groups[h]) {
        null => null,
        final v => average(v),
      }, kept[h] ?? const []),
  ];
}

String _hour(int h) => '${h.toString().padLeft(2, '0')}:00';
