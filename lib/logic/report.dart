import 'dart:math';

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
  day('Day', 'day'),
  week('Week', 'week'),
  month('Month', 'month'),
  year('Year', 'year');

  const ReportPeriod(this.label, this.noun);
  final String label;

  /// "Compared with the previous [noun]".
  final String noun;

  /// From the board's minute records (else from its daily numbers).
  bool get fromReadings => this == day;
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
    this.nowName = 'This one',
    this.beforeName = 'The one before',
    this.temps = const [],
    this.tempTops = const [],
  });

  final ReportPeriod period;

  /// What the dark and the light bars are, e.g. "Mon 30 Nov".
  final String nowName, beforeName;
  final String title;
  final List<String> labels;
  final List<double> current, previous;
  final ReportTotals now, before;

  /// The minutes the period has had so far, for the shares.
  final int spanMinutes;

  /// Average temperature in each bucket of [labels] (null: no readings),
  /// and the highest.
  final List<double?> temps, tempTops;

  /// What one temperature bar is.
  String get tempMeaning => switch (period) {
    ReportPeriod.day => 'Average temperature in each hour',
    ReportPeriod.week => 'Average temperature each day',
    ReportPeriod.month => 'Average temperature each week',
    ReportPeriod.year => 'Average temperature each month',
  };

  /// The hottest moment in one line, e.g. "Highest 29.9 °C, Tue"; null
  /// without readings.
  String? get hottest {
    var top = -1;
    for (var i = 0; i < tempTops.length; i++) {
      final t = tempTops[i];
      if (t != null && (top < 0 || t > tempTops[top]!)) top = i;
    }
    if (top < 0) return null;
    final when = period == ReportPeriod.day
        ? '${hourName(top)} to ${hourName(top + 1)}'
        : labels[top];
    return 'Highest ${tempTops[top]!.toStringAsFixed(1)} °C, $when';
  }

  /// The unit of [current] and [previous].
  String get unit => period.fromReadings ? 'min' : 'h';

  /// What one bar is, in plain words, under the chart.
  String get barMeaning => switch (period) {
    ReportPeriod.day =>
      'Each bar: minutes someone was in the room, in each hour of the day.',
    ReportPeriod.week => 'Each bar: hours someone was in the room that day.',
    ReportPeriod.month =>
      'Each bar: hours someone was in the room that week '
          '(W1 is days 1 to 7).',
    ReportPeriod.year => 'Each bar: hours someone was in the room that month.',
  };

  /// The busiest bar in one sentence, e.g. "Busiest: 12am to 1am, 45 min
  /// (Sun 29 Nov: 53 min)"; null when the room was never in use.
  String? get busiest {
    var top = -1;
    for (var i = 0; i < current.length; i++) {
      if (current[i] > 0 && (top < 0 || current[i] > current[top])) top = i;
    }
    if (top < 0) return null;
    String amount(double v) => unit == 'min'
        ? '${v.round()} min'
        : v < 1
        ? '${(v * 60).round()} min'
        : '${v.toStringAsFixed(1)} h';
    final when = period == ReportPeriod.day
        ? '${hourName(top)} to ${hourName(top + 1)}'
        : labels[top];
    final then = top < previous.length ? previous[top] : 0.0;
    return 'Busiest: $when, ${amount(current[top])} '
        '($beforeName: ${amount(then)})';
  }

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

String periodTitle(ReportPeriod period, DateTime day) {
  switch (period) {
    case ReportPeriod.week:
      final (first, after) = periodDays(period, day);
      final last = after.subtract(const Duration(days: 1));
      return '${LabTime.date(first)} to ${LabTime.date(last)} ${last.year}';
    case ReportPeriod.month:
      return '${_months[day.month - 1]} ${day.year}';
    case ReportPeriod.year:
      return '${day.year}';
    case ReportPeriod.day:
      return '${LabTime.weekdayShort[day.weekday - 1]} '
          '${LabTime.date(day)} ${day.year}';
  }
}

/// What the two sets of bars are called: the period and the one before,
/// e.g. ("Mon 30 Nov", "Sun 29 Nov").
(String, String) periodNames(ReportPeriod period, DateTime day) {
  final before = previousPeriod(period, day);
  String name(DateTime d) => switch (period) {
    ReportPeriod.day =>
      '${LabTime.weekdayShort[d.weekday - 1]} ${LabTime.date(d)}',
    ReportPeriod.week => () {
      final (first, after) = periodDays(period, d);
      return '${LabTime.date(first)} to '
          '${LabTime.date(after.subtract(const Duration(days: 1)))}';
    }(),
    ReportPeriod.month => '${_months[d.month - 1]} ${d.year}',
    ReportPeriod.year => '${d.year}',
  };
  return (name(day), name(before));
}

/// "0:00", "9:00", "15:00": an hour of the day, on the 24-hour clock.
String hourName(int h) => '${h % 24}:00';

/// Round steps for a chart's side: 4 steps from 0 up past [top], each step
/// 1, 2 or 5 times a power of ten, so the labels read 0, 1, 2, 3, 4 and
/// never 1.3, 2.5, 3.8.
double niceStep(double top) {
  final raw = top <= 0 ? 0.25 : top / 4;
  var power = 1.0;
  while (power * 10 <= raw) {
    power *= 10;
  }
  while (power > raw) {
    power /= 10;
  }
  for (final f in const [1.0, 2.0, 2.5, 5.0, 10.0]) {
    if (f * power >= raw) return f * power;
  }
  return 10 * power;
}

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

  // Temperature per bucket: the average of every reading, and the highest.
  final tempSum = List<double>.filled(count, 0);
  final tempCount = List<int>.filled(count, 0);
  final tempTops = List<double?>.filled(count, null);
  for (final d in now) {
    final b = bucketOf(DateTime.parse('${d.date}T00:00:00Z'), start);
    if (b < 0 || b >= count) continue;
    tempSum[b] += d.tempSum;
    tempCount[b] += d.tempCount;
    final m = d.tempMax;
    if (m != null && (tempTops[b] == null || m > tempTops[b]!)) {
      tempTops[b] = m;
    }
  }

  final (nowName, beforeName) = periodNames(period, anchor);
  return ReportData(
    period: period,
    title: periodTitle(period, anchor),
    nowName: nowName,
    beforeName: beforeName,
    labels: labels,
    temps: [
      for (var i = 0; i < count; i++)
        tempCount[i] == 0 ? null : tempSum[i] / tempCount[i],
    ],
    tempTops: tempTops,
    current: hours(now, start),
    previous: hours(before, prevStart),
    now: totalsOfDays(now),
    before: totalsOfDays(before),
    spanMinutes: span,
  );
}

/// One day from the minute records, hour by hour. [lightSlots] and
/// [coolingSlots] are the outputs that are lights and cooling.
ReportData reportFromReadings(
  ReportPeriod period,
  String title,
  List<DeviceReading> now,
  List<DeviceReading> before, {
  required Set<int> lightSlots,
  required Set<int> coolingSlots,
  required int spanMinutes,
  String nowName = 'This day',
  String beforeName = 'The day before',
}) {
  const count = 24;
  int bucket(DeviceReading r, List<DeviceReading> all) =>
      LabTime.wall(r.recordedAt).hour;

  List<double> inUse(List<DeviceReading> all) {
    final out = List<double>.filled(count, 0);
    for (final r in all) {
      if (r.radarPresent || r.pirMotion) {
        out[bucket(r, all)] += 1;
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
      maxTemp: [for (final r in all) ?r.hottestC]
          .fold<double?>(null, (a, b) => a == null || b > a ? b : a),
    );
  }

  final byHour = <int, List<double>>{};
  final hottest = <int, double>{};
  for (final r in now) {
    if (r.temperatureC case final t?) {
      (byHour[bucket(r, now)] ??= []).add(t);
    }
    if (r.hottestC case final t?) {
      hottest.update(bucket(r, now), (a) => max(a, t), ifAbsent: () => t);
    }
  }

  return ReportData(
    period: period,
    title: title,
    nowName: nowName,
    beforeName: beforeName,
    labels: [for (var h = 0; h < 24; h++) hourName(h)],
    temps: [
      for (var h = 0; h < count; h++)
        switch (byHour[h]) {
          final t? => t.reduce((a, b) => a + b) / t.length,
          null => null,
        },
    ],
    tempTops: [for (var h = 0; h < count; h++) hottest[h]],
    current: inUse(now),
    previous: inUse(before),
    now: totals(now),
    before: totals(before),
    spanMinutes: spanMinutes,
  );
}
