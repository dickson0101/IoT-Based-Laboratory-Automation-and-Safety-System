import 'package:flutter/material.dart';

import '../data/reading_history.dart';
import '../logic/history_buckets.dart';
import '../models/device_reading.dart';
import '../models/lab_models.dart';
import '../theme/app_theme.dart';
import 'bar_chart.dart';
import 'sensor_status_card.dart';
import 'ui_kit.dart';

/// One sensor's readings in full, opened by tapping its tile.
///
/// This is where the numbers live: today's hourly averages from the records
/// the board stores once a minute, the thresholds the reading is judged
/// against, and what the current value means.
class ReadingSheet extends StatefulWidget {
  const ReadingSheet({
    super.key,
    required this.reading,
    required this.warningAt,
    required this.criticalAt,
  });

  final SensorReading reading;

  /// Thresholds for this reading, when it has any.
  final double? warningAt;
  final double? criticalAt;

  static Future<void> show(
    BuildContext context, {
    required SensorReading reading,
    double? warningAt,
    double? criticalAt,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => ReadingSheet(
        reading: reading,
        warningAt: warningAt,
        criticalAt: criticalAt,
      ),
    );
  }

  @override
  State<ReadingSheet> createState() => _ReadingSheetState();
}

class _ReadingSheetState extends State<ReadingSheet> {
  /// Which recorded series this reading's chart draws, by its tile label.
  late final HistoryMetric? _metric = switch (widget.reading.label) {
    'Temperature' => HistoryMetric.temperature,
    'Humidity' => HistoryMetric.humidity,
    'Light intensity' => HistoryMetric.light,
    'Smoke' => HistoryMetric.smoke,
    'Occupancy' => HistoryMetric.occupancy,
    _ => null,
  };

  late final Future<List<DeviceReading>> _today = loadReadings(
    since: HistoryRange.today.start(DateTime.now()),
  );

  SensorReading get reading => widget.reading;
  double? get warningAt => widget.warningAt;
  double? get criticalAt => widget.criticalAt;

  /// Today's hourly bars, or a line saying why there are none.
  Widget _todayChart(BuildContext context, HistoryMetric metric) {
    final muted = AppTheme.muted(context);
    return FutureBuilder<List<DeviceReading>>(
      future: _today,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          );
        }
        final buckets = bucketReadings(
          snapshot.data ?? const [],
          HistoryRange.today,
          metric,
        );
        if (buckets.isEmpty) {
          return Text(
            snapshot.hasError
                ? "Today's records could not be loaded."
                : 'No records yet today. The board stores one every minute '
                      'while it is connected.',
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: muted),
          );
        }
        final peak = buckets
            .map((b) => b.value)
            .reduce((a, b) => a > b ? a : b);
        return BarChart(
          data: [
            for (final b in buckets)
              BarDatum(
                label: b.label,
                value: b.value,
                highlight: b.value == peak,
              ),
          ],
          unit: metric.unit,
          height: 190,
          yAxisTitle: metric == HistoryMetric.occupancy
              ? '% of time in use'
              : 'Average (${metric.unit.trim()})',
          xAxisTitle: 'Hour of the day (each bar = 1 hour)',
          baselineAtZero: metric != HistoryMetric.temperature,
          highlightColor: StatusLevel.warning.color(context),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = AppTheme.muted(context);
    final metric = _metric;

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: reading.status.surface(context),
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: Icon(
                    reading.icon,
                    size: 21,
                    color: reading.status.color(context),
                  ),
                ),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(reading.label, style: theme.textTheme.titleLarge),
                      const SizedBox(height: 5),
                      StatusPill(level: reading.status),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),

            // The current value, large enough to be the answer.
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 18),
              decoration: BoxDecoration(
                color: AppTheme.raised(context),
                borderRadius: BorderRadius.circular(AppTheme.radius),
              ),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        reading.value,
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontSize: 42,
                          height: 1,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      if (reading.unit.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 6, left: 4),
                          child: Text(
                            reading.unit,
                            style: theme.textTheme.titleMedium?.copyWith(
                              color: muted,
                            ),
                          ),
                        ),
                    ],
                  ),
                  if (reading.detail != null) ...[
                    const SizedBox(height: 8),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: Text(
                        reading.detail!,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: muted,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 22),

            if (metric != null) ...[
              SectionHeader(title: 'Today'),
              Card(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 16, 14, 12),
                  child: _todayChart(context, metric),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                'Each bar is the average for one hour, from the board.'
                '${metric == HistoryMetric.occupancy ? ' Occupancy is the share of the hour the room was in use.' : ''}',
                style: theme.textTheme.bodySmall?.copyWith(color: muted),
              ),
              const SizedBox(height: 22),
            ],

            if (warningAt != null || criticalAt != null) ...[
              SectionCard(
                title: 'Thresholds',
                children: ruledList(context, [
                  if (warningAt != null)
                    DataRow2(
                      label: 'Cooling turns on above',
                      value: '${warningAt!.toStringAsFixed(0)} °C',
                      trailing: StatusPill(
                        level: StatusLevel.normal,
                        text: 'No alert',
                      ),
                    ),
                  if (criticalAt != null)
                    DataRow2(
                      label: 'Danger above',
                      value: '${criticalAt!.toStringAsFixed(0)} °C',
                      trailing: StatusPill(
                        level: StatusLevel.critical,
                        text: 'Red alert',
                      ),
                    ),
                ]),
              ),
              const SizedBox(height: 22),
            ],

            SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                onPressed: () => Navigator.of(context).maybePop(),
                child: const Text('Close'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
