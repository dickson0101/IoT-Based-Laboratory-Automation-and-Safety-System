import '../models/device_reading.dart';
import 'lab_time.dart';

/// Which reading the chart shows.
enum HistoryMetric {
  temperature('Temperature', ' °C'),
  humidity('Humidity', ' %'),
  smoke('Gas', ' mV'),
  occupancy('Occupancy', '');

  const HistoryMetric(this.label, this.unit);
  final String label;
  final String unit;

  String show(double v) =>
      '${v.toStringAsFixed(this == temperature ? 1 : 0)}$unit';
}

/// How far the chart is opened: a day of hours, an hour of minutes, or a
/// minute of seconds.
enum HistoryLevel {
  day(24, 3600),
  hour(60, 60),
  minute(60, 1);

  const HistoryLevel(this.count, this.seconds);

  /// How many bars, and how many seconds each one covers.
  final int count, seconds;
}

/// One value, at [at] seconds since the lab's midnight.
typedef HistorySample = ({int at, double value});

/// Seconds since the lab's midnight when [r] was recorded.
int secondOf(DeviceReading r) {
  final wall = LabTime.wall(r.recordedAt);
  return LabTime.minuteOf(wall) * 60 + wall.second;
}

/// Everything measured in one day, oldest first: each second where the board
/// kept them, otherwise the one reading of that minute. What a sensor failed
/// to read is left out, never zero. Occupancy is 1 with someone in, else 0.
List<HistorySample> samplesOf(
  List<DeviceReading> readings,
  HistoryMetric metric,
) {
  final out = <HistorySample>[];
  for (final r in readings) {
    final at = secondOf(r);
    final before = out.length;
    if (r.secondsFrom case final from?) {
      final first = at - (r.recordedAt.millisecondsSinceEpoch ~/ 1000 - from);
      final values = _seconds(r, metric);
      for (var i = 0; i < values.length; i++) {
        final value = values[i];
        // The last of the day before belongs to that day.
        if (value != null && first + i >= 0 && first + i < 86400) {
          out.add((at: first + i, value: value));
        }
      }
    }
    if (out.length == before) {
      final value = switch (metric) {
        HistoryMetric.temperature => r.hottestC,
        HistoryMetric.humidity => r.humidityPercent,
        HistoryMetric.smoke => r.highestGasMv.toDouble(),
        HistoryMetric.occupancy => _inside(r) ? 1.0 : 0.0,
      };
      if (value != null) out.add((at: at, value: value));
    }
  }
  return out..sort((a, b) => a.at.compareTo(b.at));
}

bool _inside(DeviceReading r) => r.radarPresent || r.pirMotion;

List<double?> _seconds(DeviceReading r, HistoryMetric metric) =>
    switch (metric) {
      HistoryMetric.temperature => _numbers(r.temperatureSeconds),
      HistoryMetric.humidity => _numbers(r.humiditySeconds),
      HistoryMetric.smoke => _numbers(r.smokeSeconds),
      HistoryMetric.occupancy => [
        for (final c in (r.presentSeconds ?? '').split(''))
          switch (c) {
            '1' => 1,
            '0' => 0,
            _ => null,
          },
      ],
    };

List<double?> _numbers(String? list) => list == null
    ? const []
    : [for (final part in list.split(',')) double.tryParse(part)];

/// One bar: a stretch of the day and the highest value in it.
class HistorySlot {
  const HistorySlot(this.start, this.value);

  /// Seconds since midnight where it begins.
  final int start;

  /// Null leaves it empty: nothing was recorded then.
  final double? value;
}

/// The bars of [level], from [from] seconds since midnight. Each is the
/// highest value in its stretch, so a peak of one second shows at every
/// level. Occupancy over a day is the minutes with someone in, each hour.
List<HistorySlot> slotsOf(
  List<HistorySample> samples,
  HistoryMetric metric,
  HistoryLevel level,
  int from,
) {
  final highest = List<double?>.filled(level.count, null);
  final minutes = List.generate(level.count, (_) => <int>{});
  for (final s in samples) {
    final i = (s.at - from) ~/ level.seconds;
    if (s.at < from || i >= level.count) continue;
    final old = highest[i];
    if (old == null || s.value > old) highest[i] = s.value;
    if (s.value > 0) minutes[i].add(s.at ~/ 60);
  }
  final share = metric == HistoryMetric.occupancy && level == HistoryLevel.day;
  return [
    for (var i = 0; i < level.count; i++)
      HistorySlot(
        from + i * level.seconds,
        share && highest[i] != null ? minutes[i].length.toDouble() : highest[i],
      ),
  ];
}

/// "15:22", or "15:22:07" with seconds; the end of the day is "24:00".
String clockOf(int second, {bool seconds = false}) =>
    '${second == 86400 ? '24:00' : LabTime.clock(second ~/ 60)}'
    '${seconds ? ':${LabTime.two(second % 60)}' : ''}';
