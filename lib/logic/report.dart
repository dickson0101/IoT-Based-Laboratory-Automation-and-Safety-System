import '../models/device_reading.dart';
import 'lab_time.dart';

/// One day's numbers, as the board keeps them in `dailyStats/{date}`.
class DayStat {
  const DayStat({
    required this.date,
    this.minutes = 0,
    this.occupied = 0,
    this.lights = 0,
    this.cooling = 0,
    this.alarms = 0,
    this.tempSum = 0,
    this.tempCount = 0,
    this.tempMax,
  });

  /// "2026-11-30".
  final String date;

  /// Minutes the board was on and measuring.
  final int minutes;
  final int occupied, lights, cooling, alarms;
  final double tempSum;
  final int tempCount;
  final double? tempMax;

  static DayStat fromMap(Map<String, dynamic> d) {
    int i(String k) => (d[k] is num) ? (d[k] as num).toInt() : 0;
    double? f(String k) => (d[k] is num) ? (d[k] as num).toDouble() : null;
    return DayStat(
      date: d['date'] is String ? d['date'] as String : '',
      minutes: i('minutes'),
      occupied: i('occupiedMinutes'),
      lights: i('lightMinutes'),
      cooling: i('coolingMinutes'),
      alarms: i('alarms'),
      tempSum: f('tempSum') ?? 0,
      tempCount: i('tempCount'),
      tempMax: f('tempMax'),
    );
  }
}

/// How long a report covers.
enum ReportPeriod {
  hour('Hour', 'last hour'),
  day('Day', 'day'),
  week('Week', 'week'),
  month('Month', 'month'),
  year('Year', 'year');

  const ReportPeriod(this.label, this.noun);
  final String label;

  /// "Compared with the previous [noun]".
  final String noun;

  /// From the board's minute records (else from its daily numbers).
  bool get fromReadings => this == hour || this == day;
}

/// The totals of one stretch of time.
class ReportTotals {
  const ReportTotals({
    this.boardMinutes = 0,
    this.occupied = 0,
    this.lights = 0,
    this.cooling = 0,
    this.alarms = 0,
    this.avgTemp,
    this.maxTemp,
  });

  final int boardMinutes, occupied, lights, cooling, alarms;
  final double? avgTemp, maxTemp;
}

/// Everything one report shows: the totals now and before, and "hours in
/// use" (minutes for an hour) bucket by bucket, now against before.
class ReportData {
  const ReportData({
    required this.period,
    required this.title,
    required this.labels,
    required this.current,
    required this.previous,
    required this.now,
    required this.before,
    required this.spanMinutes,
  });

  final ReportPeriod period;
  final String title;
  final List<String> labels;
  final List<double> current, previous;
  final ReportTotals now, before;

  /// The minutes the period has had so far, for the shares.
  final int spanMinutes;

  /// The unit of [current] and [previous].
  String get unit => period == ReportPeriod.hour ? 'min' : 'h';

  /// Change from before, in whole percent; null when there is nothing to
  /// compare with.
  static int? change(num now, num before) =>
      before == 0 ? null : ((now - before) / before * 100).round();
}

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// The first day (lab date, UTC midnight) of the period holding [day], and
/// the first day after it.
(DateTime, DateTime) periodDays(ReportPeriod period, DateTime day) =>
    switch (period) {
      ReportPeriod.week => (
        day.subtract(Duration(days: day.weekday - 1)),
        day
            .subtract(Duration(days: day.weekday - 1))
            .add(const Duration(days: 7)),
      ),
      ReportPeriod.month => (
        DateTime.utc(day.year, day.month),
        DateTime.utc(day.year, day.month + 1),
      ),
      ReportPeriod.year => (DateTime.utc(day.year), DateTime.utc(day.year + 1)),
      _ => (day, day.add(const Duration(days: 1))),
    };

/// The same period one step earlier.
DateTime previousPeriod(ReportPeriod period, DateTime day) => switch (period) {
  ReportPeriod.week => day.subtract(const Duration(days: 7)),
  ReportPeriod.month => DateTime.utc(day.year, day.month - 1, 1),
  ReportPeriod.year => DateTime.utc(day.year - 1, 1, 1),
  _ => day.subtract(const Duration(days: 1)),
};

String periodTitle(ReportPeriod period, DateTime day) => switch (period) {
  ReportPeriod.week => 'Week of ${LabTime.date(periodDays(period, day).$1)}',
  ReportPeriod.month => '${_months[day.month - 1]} ${day.year}',
  ReportPeriod.year => '${day.year}',
  ReportPeriod.day => LabTime.date(day),
  ReportPeriod.hour => 'The last hour',
};

ReportTotals totalsOfDays(Iterable<DayStat> days) {
  var minutes = 0, occupied = 0, lights = 0, cooling = 0, alarms = 0;
  var tempSum = 0.0, tempCount = 0;
  double? maxTemp;
  for (final d in days) {
    minutes += d.minutes;
    occupied += d.occupied;
    lights += d.lights;
    cooling += d.cooling;
    alarms += d.alarms;
    tempSum += d.tempSum;
    tempCount += d.tempCount;
    final m = d.tempMax;
    if (m != null && (maxTemp == null || m > maxTemp)) maxTemp = m;
  }
  return ReportTotals(
    boardMinutes: minutes,
    occupied: occupied,
    lights: lights,
    cooling: cooling,
    alarms: alarms,
    avgTemp: tempCount == 0 ? null : tempSum / tempCount,
    maxTemp: maxTemp,
  );
}

/// Week, month or year from the board's daily numbers. [now] and [before]
/// are the days of this period and the previous one; [today] limits how much
/// of the period has passed.
ReportData reportFromDays(
  ReportPeriod period,
  DateTime anchor,
  List<DayStat> now,
  List<DayStat> before,
  DateTime today,
) {
  final (start, end) = periodDays(period, anchor);
  final (prevStart, _) = periodDays(period, previousPeriod(period, anchor));
  final passedEnd = today.isBefore(end)
      ? today.add(const Duration(days: 1))
      : end;
  final span = passedEnd.isAfter(start)
      ? passedEnd.difference(start).inMinutes
      : 0;

  // Buckets: days of the week, weeks of the month, months of the year.
  int bucketOf(DateTime d, DateTime first) => switch (period) {
    ReportPeriod.year => d.month - 1,
    ReportPeriod.month => (d.day - 1) ~/ 7,
    _ => d.difference(first).inDays,
  };
  final count = switch (period) {
    ReportPeriod.year => 12,
    ReportPeriod.month => 5,
    _ => 7,
  };
  final labels = switch (period) {
    ReportPeriod.year => _months,
    ReportPeriod.month => const ['W1', 'W2', 'W3', 'W4', 'W5'],
    _ => LabTime.weekdayShort,
  };
  List<double> hours(List<DayStat> days, DateTime first) {
    final h = List<double>.filled(count, 0);
    for (final d in days) {
      final date = DateTime.parse('${d.date}T00:00:00Z');
      final b = bucketOf(date, first);
      if (b >= 0 && b < count) h[b] += d.occupied / 60;
    }
    return h;
  }

  return ReportData(
    period: period,
    title: periodTitle(period, anchor),
    labels: labels,
    current: hours(now, start),
    previous: hours(before, prevStart),
    now: totalsOfDays(now),
    before: totalsOfDays(before),
    spanMinutes: span,
  );
}

/// Hour or day from the minute records. [lightSlots] and [coolingSlots] are
/// the outputs that are lights and cooling.
ReportData reportFromReadings(
  ReportPeriod period,
  String title,
  List<DeviceReading> now,
  List<DeviceReading> before, {
  required Set<int> lightSlots,
  required Set<int> coolingSlots,
  required int spanMinutes,
}) {
  final hourly = period == ReportPeriod.day;
  final count = hourly ? 24 : 12;
  int bucket(DeviceReading r, List<DeviceReading> all) {
    if (hourly) return LabTime.wall(r.recordedAt).hour;
    final first = all.first.recordedAt;
    return (r.recordedAt.difference(first).inMinutes ~/ 5).clamp(0, count - 1);
  }

  List<double> inUse(List<DeviceReading> all) {
    final out = List<double>.filled(count, 0);
    for (final r in all) {
      if (r.radarPresent || r.pirMotion) {
        out[bucket(r, all)] += hourly ? 1 / 60 : 1;
      }
    }
    return out;
  }

  ReportTotals totals(List<DeviceReading> all) {
    final temps = [for (final r in all) ?r.temperatureC];
    bool any(DeviceReading r, Set<int> slots) =>
        slots.any((s) => r.outputs[s] == true);
    return ReportTotals(
      boardMinutes: all.length,
      occupied: all.where((r) => r.radarPresent || r.pirMotion).length,
      lights: all.where((r) => any(r, lightSlots)).length,
      cooling: all.where((r) => any(r, coolingSlots)).length,
      avgTemp: temps.isEmpty
          ? null
          : temps.reduce((a, b) => a + b) / temps.length,
      maxTemp: temps.isEmpty ? null : temps.reduce((a, b) => a > b ? a : b),
    );
  }

  return ReportData(
    period: period,
    title: title,
    labels: hourly
        ? [for (var h = 0; h < 24; h++) '$h']
        : [for (var i = 0; i < 12; i++) '${i * 5}'],
    current: inUse(now),
    previous: inUse(before),
    now: totals(now),
    before: totals(before),
    spanMinutes: spanMinutes,
  );
}
