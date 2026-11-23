import 'package:flutter/material.dart';

import '../data/reading_history.dart';
import '../logic/booking_policy.dart';
import '../logic/history_buckets.dart';
import '../logic/lab_time.dart';
import '../models/booking.dart';
import '../models/device_reading.dart';
import '../models/lab_models.dart';
import '../models/lab_records.dart';
import '../state/lab_state.dart';
import '../theme/app_theme.dart';
import '../widgets/action_feedback.dart';
import '../widgets/bar_chart.dart';
import '../widgets/status_pill.dart';
import '../widgets/ui_kit.dart';
import 'alert_report_screen.dart';

/// What the room did over the last hour or today, from the records the
/// controller stores once a minute, plus the alerts raised in that time.
class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  // The short range first: a whole day is 1,440 reads of the free 50,000.
  HistoryRange _range = HistoryRange.lastHour;
  HistoryMetric _metric = HistoryMetric.temperature;
  late Future<List<DeviceReading>> _records = _load();

  Future<List<DeviceReading>> _load() async => [
    for (final r in await loadReadings(since: _range.start(DateTime.now())))
      if (!r.demo) r,
  ];

  void _setRange(HistoryRange range) {
    setState(() {
      _range = range;
      _records = _load();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('History & reports'),
        actions: [
          IconButton(
            onPressed: () => setState(() => _records = _load()),
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          children: [
            // Filters use their own labels above each field so no floating
            // label can clip against the card edge.
            SectionCard(
              title: 'Filters',
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
              children: [
                LayoutBuilder(
                  builder: (context, constraints) {
                    final rangeField = _FilterField<HistoryRange>(
                      label: 'Date range',
                      value: _range,
                      options: HistoryRange.values,
                      labelOf: (r) => r.label,
                      onChanged: _setRange,
                    );
                    final sensorField = _FilterField<HistoryMetric>(
                      label: 'Sensor',
                      value: _metric,
                      options: HistoryMetric.values,
                      labelOf: (m) => m.label,
                      onChanged: (m) => setState(() => _metric = m),
                    );

                    // Side by side only when both fields stay legible.
                    if (constraints.maxWidth < 380) {
                      return Column(
                        children: [
                          rangeField,
                          const SizedBox(height: 14),
                          sensorField,
                        ],
                      );
                    }
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: rangeField),
                        const SizedBox(width: 14),
                        Expanded(child: sensorField),
                      ],
                    );
                  },
                ),
              ],
            ),
            const SizedBox(height: 20),
            FutureBuilder<List<DeviceReading>>(
              future: _records,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Padding(
                    padding: EdgeInsets.all(32),
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                if (snapshot.hasError) {
                  return _Notice(
                    icon: Icons.cloud_off_outlined,
                    text:
                        'Records could not be loaded. Check the connection '
                        'and tap refresh.',
                  );
                }
                final records = snapshot.data ?? const <DeviceReading>[];
                if (records.isEmpty) {
                  return _Notice(
                    icon: Icons.hourglass_empty,
                    text:
                        'No records for ${_range.label.toLowerCase()} yet. '
                        'The board stores one every minute while it is '
                        'connected.',
                  );
                }
                return Column(
                  children: [
                    SectionCard(
                      title: _metric.label,
                      action: Text(
                        _range.label,
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(color: AppTheme.muted(context)),
                      ),
                      padding: const EdgeInsets.fromLTRB(14, 16, 14, 14),
                      children: [
                        _TrendChart(
                          buckets: bucketReadings(records, _range, _metric),
                          metric: _metric,
                          range: _range,
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    _Summary(records: records, range: _range),
                  ],
                );
              },
            ),
            const SizedBox(height: 26),
            _AlertHistory(alerts: LabScope.of(context).alerts),
            const SizedBox(height: 26),
            const _BookingProblems(),
            const SizedBox(height: 26),
            _MissedSessions(items: LabScope.of(context).attendance),
          ],
        ),
      ),
    );
  }
}

/// A short message in place of the chart.
class _Notice extends StatelessWidget {
  const _Notice({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final muted = AppTheme.muted(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Row(
          children: [
            Icon(icon, color: muted),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                text,
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: muted),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Counts that answer "how was the room used": each record is one minute.
class _Summary extends StatelessWidget {
  const _Summary({required this.records, required this.range});

  final List<DeviceReading> records;
  final HistoryRange range;

  static String _duration(int minutes) =>
      minutes < 60 ? '$minutes min' : '${minutes ~/ 60} h ${minutes % 60} min';

  @override
  Widget build(BuildContext context) {
    final inUse = records.where((r) => r.radarPresent || r.pirMotion).length;
    final temps = [for (final r in records) ?r.temperatureC];
    final peakTemp = temps.isEmpty
        ? null
        : temps.reduce((a, b) => a > b ? a : b);
    // The level the board alarms at.
    final hot = peakTemp != null && peakTemp >= 45;

    return SectionCard(
      title: 'Summary · ${range.label.toLowerCase()}',
      children: ruledList(context, [
        DataRow2(
          label: 'Peak temperature',
          value: peakTemp == null ? '—' : '${peakTemp.toStringAsFixed(1)} °C',
          emphasis: true,
          trailing: StatusPill(
            level: hot ? StatusLevel.critical : StatusLevel.normal,
            text: hot ? 'Danger' : 'Normal',
          ),
        ),
        DataRow2(label: 'In use', value: _duration(inUse)),
        DataRow2(label: 'Empty', value: _duration(records.length - inUse)),
        DataRow2(label: 'Records', value: '${records.length}'),
      ]),
    );
  }
}

/// The alerts on record, newest first.
class _AlertHistory extends StatelessWidget {
  const _AlertHistory({required this.alerts});

  final List<AlertItem> alerts;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = AppTheme.muted(context);

    return SectionCard(
      title: 'Alert history',
      children: alerts.isEmpty
          ? [
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Text(
                  'No alerts on record.',
                  style: theme.textTheme.bodyMedium?.copyWith(color: muted),
                ),
              ),
            ]
          : ruledList(context, [
              for (final alert in alerts)
                InkWell(
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => AlertReportScreen(alertId: alert.id),
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          alert.title,
                          style: theme.textTheme.bodyLarge?.copyWith(
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          [
                            LabTime.stamp(
                              alert.occurredAt,
                              LabScope.of(context).now,
                            ),
                            ?alert.acknowledgedBy,
                            if (alert.demo) 'demo',
                          ].join(' · '),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: muted,
                          ),
                        ),
                        const SizedBox(height: 6),
                        StatusPill(
                          level: switch (alert.stage) {
                            AlertStage.confirmed => StatusLevel.critical,
                            AlertStage.suspected ||
                            AlertStage.clear ||
                            AlertStage.fault => StatusLevel.warning,
                            AlertStage.legacy => StatusLevel.offline,
                            _ => StatusLevel.normal,
                          },
                          text: alert.stage.label,
                        ),
                      ],
                    ),
                  ),
                ),
            ]),
    );
  }
}

/// Bookings that were late or not kept, with who made them.
class _BookingProblems extends StatelessWidget {
  const _BookingProblems();

  @override
  Widget build(BuildContext context) {
    final lab = LabScope.of(context);
    final found = <(BookingRecord, BookingOutcome)>[];
    for (final record in lab.bookingRecords) {
      final outcome = lab.outcomeOf(record);
      if (outcome == BookingOutcome.late || outcome == BookingOutcome.noShow) {
        found.add((record, outcome));
      }
    }
    found.sort((a, b) {
      final byDate = b.$1.booking.date.compareTo(a.$1.booking.date);
      return byDate != 0
          ? byDate
          : b.$1.booking.startMinute.compareTo(a.$1.booking.startMinute);
    });

    Widget row(BookingRecord record, BookingOutcome outcome) {
      final b = record.booking;
      final late = outcome == BookingOutcome.late;
      final excused = record.excusedBy;
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(b.byName, style: Theme.of(context).textTheme.titleSmall),
            Hint(
              '${LabTime.date(b.day)}, ${LabTime.clock(b.startMinute)} to '
              '${LabTime.clock(b.endMinute)}: ${b.purpose}',
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                StatusPill(
                  level: late || excused != null
                      ? StatusLevel.offline
                      : StatusLevel.warning,
                  text: late
                      ? 'Late'
                      : excused != null
                      ? 'No-show, excused'
                      : 'No-show',
                ),
                if (lab.isAdmin && !late && excused == null)
                  TextButton(
                    onPressed: () => runAction(
                      context,
                      lab.excuseBooking(record),
                      done: 'Excused. It does not count.',
                    ),
                    child: const Text('Excuse'),
                  ),
              ],
            ),
            if (excused != null) Hint('Excused by $excused'),
          ],
        ),
      );
    }

    return SectionCard(
      title: 'Bookings not kept',
      children: found.isEmpty
          ? const [
              Padding(
                padding: EdgeInsets.symmetric(vertical: 14),
                child: Text('Every booking was kept.'),
              ),
            ]
          : [
              ...ruledList(context, [
                for (final (record, outcome) in found) row(record, outcome),
              ]),
              const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: Hint(
                  'The sensors only know that someone was in, not who. '
                  'Excuse it if they had a reason or the sensor was wrong.',
                ),
              ),
            ],
    );
  }
}

/// Classes the board found empty. Demo ones are not counted.
class _MissedSessions extends StatelessWidget {
  const _MissedSessions({required this.items});

  final List<AttendanceItem> items;

  @override
  Widget build(BuildContext context) {
    final counted = [
      for (final item in items)
        if (!item.demo && item.result == AttendanceResult.noShow) item,
    ];
    return SectionCard(
      title: 'No one came',
      children: counted.isEmpty
          ? const [
              Padding(
                padding: EdgeInsets.symmetric(vertical: 14),
                child: Text('No missed classes on record.'),
              ),
            ]
          : ruledList(context, [
              for (final item in counted)
                DataRow2(
                  label: item.title,
                  value: '${item.date}, ${LabTime.clock(item.start)}',
                ),
            ]),
    );
  }
}

/// A labelled dropdown whose label sits above the field rather than floating
/// on its border, so it can never clip against a container edge.
class _FilterField<T> extends StatelessWidget {
  const _FilterField({
    required this.label,
    required this.value,
    required this.options,
    required this.labelOf,
    required this.onChanged,
  });

  final String label;
  final T value;
  final List<T> options;
  final String Function(T) labelOf;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: AppTheme.label(context)),
        const SizedBox(height: 6),
        DropdownButtonFormField<T>(
          initialValue: value,
          isExpanded: true,
          decoration: const InputDecoration(
            contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          ),
          items: [
            for (final option in options)
              DropdownMenuItem(
                value: option,
                child: Text(labelOf(option), overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (selected) {
            if (selected != null) onChanged(selected);
          },
        ),
      ],
    );
  }
}

/// The selected reading as a bar chart, with the peak called out.
class _TrendChart extends StatelessWidget {
  const _TrendChart({
    required this.buckets,
    required this.metric,
    required this.range,
  });

  final List<HistoryBucket> buckets;
  final HistoryMetric metric;
  final HistoryRange range;

  String _format(double v) => metric == HistoryMetric.temperature
      ? '${v.toStringAsFixed(1)}${metric.unit}'
      : '${v.toStringAsFixed(0)}${metric.unit}';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = AppTheme.muted(context);
    if (buckets.isEmpty) {
      return Text(
        'No ${metric.label.toLowerCase()} readings in this range.',
        style: theme.textTheme.bodyMedium?.copyWith(color: muted),
      );
    }

    final values = [for (final b in buckets) b.value];
    final peak = values.reduce((a, b) => a > b ? a : b);
    final lowest = values.reduce((a, b) => a < b ? a : b);
    final average = values.reduce((a, b) => a + b) / values.length;
    final peakColor = metric == HistoryMetric.temperature
        ? StatusLevel.warning.color(context)
        : theme.colorScheme.primary;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        BarChart(
          data: [
            for (final b in buckets)
              BarDatum(
                label: b.label,
                value: b.value,
                highlight: b.value == peak,
              ),
          ],
          unit: metric.unit,
          height: 200,
          yAxisTitle: metric == HistoryMetric.occupancy
              ? '% of time in use'
              : 'Average ${metric.label.toLowerCase()} (${metric.unit.trim()})',
          xAxisTitle: range == HistoryRange.lastHour
              ? 'Time (each bar = 5 minutes)'
              : 'Hour of the day (each bar = 1 hour)',
          highlightColor: peakColor,
          // Shares and counts start at zero; temperature does not, and
          // plotting it from zero would flatten the whole series.
          baselineAtZero: metric != HistoryMetric.temperature,
        ),
        const SizedBox(height: 14),
        Divider(height: 1, color: AppTheme.line(context)),
        const SizedBox(height: 12),
        Row(
          children: [
            _Figure(label: 'Peak', value: _format(peak), color: peakColor),
            _Figure(label: 'Average', value: _format(average)),
            _Figure(label: 'Lowest', value: _format(lowest)),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          '${range == HistoryRange.lastHour ? '5-minute' : 'Hourly'} '
          'averages from the board'
          '${metric == HistoryMetric.occupancy ? ' · share of time in use' : ''}',
          style: theme.textTheme.bodySmall?.copyWith(color: muted),
        ),
      ],
    );
  }
}

/// One summary figure under the chart.
class _Figure extends StatelessWidget {
  const _Figure({required this.label, required this.value, this.color});

  final String label;
  final String value;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: AppTheme.label(context)),
          const SizedBox(height: 4),
          Text(
            value,
            style: theme.textTheme.titleSmall?.copyWith(
              color: color,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}
