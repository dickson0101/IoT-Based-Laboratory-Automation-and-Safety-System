import 'package:flutter/material.dart';

import '../data/mock_data.dart';
import '../models/lab_models.dart';
import '../theme/app_theme.dart';
import 'bar_chart.dart';
import 'sensor_status_card.dart';
import 'ui_kit.dart';

/// One sensor's readings in full, opened by tapping its tile.
///
/// The tile shows a sparkline, which says the shape but not the numbers. This
/// is where the numbers live: a labelled chart, the thresholds it is judged
/// against, and what the current value means.
class ReadingSheet extends StatelessWidget {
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

  /// The recorded series this reading belongs to, if any.
  List<BarDatum>? _series() {
    final trend = MockData.trend;

    switch (reading.label) {
      case 'Temperature':
        final values = trend.map((p) => p.temperature).toList();
        final peak = values.reduce((a, b) => a > b ? a : b);
        return [
          for (var i = 0; i < trend.length; i++)
            BarDatum(
              label: trend[i].label.split(':').first,
              value: values[i],
              highlight: values[i] == peak,
            ),
        ];
      case 'Occupancy':
        final values = trend.map((p) => p.occupancy.toDouble()).toList();
        final peak = values.reduce((a, b) => a > b ? a : b);
        return [
          for (var i = 0; i < trend.length; i++)
            BarDatum(
              label: trend[i].label.split(':').first,
              value: values[i],
              highlight: values[i] == peak,
            ),
        ];
      default:
        return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = AppTheme.muted(context);
    final series = _series();
    final isCount = reading.label == 'Occupancy';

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

            if (series != null) ...[
              SectionHeader(title: 'Today'),
              Card(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 16, 14, 12),
                  child: BarChart(
                    data: series,
                    unit: isCount ? '' : ' °C',
                    height: 190,
                    baselineAtZero: isCount,
                    highlightColor: StatusLevel.warning.color(context),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                'Each bar is one hour. Tap and hold a bar to read its exact '
                'value.',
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
                      label: 'Warning above',
                      value: '${warningAt!.toStringAsFixed(0)} °C',
                      trailing: StatusPill(
                        level: StatusLevel.warning,
                        text: 'Warning',
                      ),
                    ),
                  if (criticalAt != null)
                    DataRow2(
                      label: 'Critical above',
                      value: '${criticalAt!.toStringAsFixed(0)} °C',
                      trailing: StatusPill(
                        level: StatusLevel.critical,
                        text: 'Critical',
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
