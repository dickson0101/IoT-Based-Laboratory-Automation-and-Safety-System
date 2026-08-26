import 'package:flutter/material.dart';

import '../data/mock_data.dart';
import '../state/lab_state.dart';
import '../models/lab_models.dart';
import '../theme/app_theme.dart';
import '../widgets/bar_chart.dart';
import '../widgets/ui_kit.dart';
import '../widgets/sensor_status_card.dart';

/// Static history page. Trends are drawn with plain containers so that no
/// charting package is required.
class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  String _range = MockData.dateRanges.first;
  String _category = MockData.sensorCategories.first;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = AppTheme.muted(context);

    return Scaffold(
      appBar: AppBar(title: const Text('History and Logs')),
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
                    final dateField = _FilterField(
                      label: 'Date range',
                      value: _range,
                      options: MockData.dateRanges,
                      onChanged: (value) => setState(() => _range = value),
                    );
                    final sensorField = _FilterField(
                      label: 'Sensor',
                      value: _category,
                      options: MockData.sensorCategories,
                      onChanged: (value) => setState(() => _category = value),
                    );
                    // Both series are drawn below; this filter narrows the
                    // log rather than swapping the chart.

                    // Side by side only when both fields stay legible.
                    if (constraints.maxWidth < 380) {
                      return Column(
                        children: [
                          dateField,
                          const SizedBox(height: 14),
                          sensorField,
                        ],
                      );
                    }
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: dateField),
                        const SizedBox(width: 14),
                        Expanded(child: sensorField),
                      ],
                    );
                  },
                ),
              ],
            ),
            const SizedBox(height: 20),
            SectionCard(
              title: 'Temperature',
              action: Text(
                _range,
                style: theme.textTheme.bodySmall?.copyWith(color: muted),
              ),
              padding: const EdgeInsets.fromLTRB(14, 16, 14, 14),
              children: const [_TrendChart(showTemperature: true)],
            ),
            const SizedBox(height: 20),
            SectionCard(
              title: 'Occupancy',
              action: Text(
                _range,
                style: theme.textTheme.bodySmall?.copyWith(color: muted),
              ),
              padding: const EdgeInsets.fromLTRB(14, 16, 14, 14),
              children: const [_TrendChart(showTemperature: false)],
            ),
            const SizedBox(height: 26),
            SectionCard(
              title: 'Daily summary',
              children: ruledList(context, const [
                DataRow2(
                  label: 'Peak temperature',
                  value: '29.5 °C',
                  emphasis: true,
                  trailing: StatusPill(
                    level: StatusLevel.warning,
                    text: 'High',
                  ),
                ),
                DataRow2(
                  label: 'Peak occupancy',
                  value: '22 people',
                  emphasis: true,
                  trailing: StatusPill(
                    level: StatusLevel.normal,
                    text: 'Normal',
                  ),
                ),
                DataRow2(label: 'Average temperature', value: '25.9 °C'),
                DataRow2(label: 'Vacant duration', value: '3 h 40 min'),
              ]),
            ),
            const SizedBox(height: 26),
            SectionHeader(
              title: 'System action log',
              action: Text(
                '${MockData.systemLog.length} entries',
                style: theme.textTheme.bodySmall?.copyWith(color: muted),
              ),
            ),
            Card(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 4, 14, 4),
                child: Column(
                  children: ruledList(context, [
                    for (final entry in MockData.systemLog.reversed)
                      _LogRow(entry: entry),
                  ]),
                ),
              ),
            ),
            const SizedBox(height: 26),
            SectionCard(
              title: 'Alert history',
              children: ruledList(context, [
                for (final alert in LabScope.of(context).alerts)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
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
                                alert.timestamp,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        StatusPill(level: alert.level, text: alert.statusLabel),
                      ],
                    ),
                  ),
              ]),
            ),
          ],
        ),
      ),
    );
  }
}

/// Simple bar presentation drawn with sized containers.
/// A labelled dropdown whose label sits above the field rather than floating
/// on its border, so it can never clip against a container edge.
class _FilterField extends StatelessWidget {
  const _FilterField({
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  final String label;
  final String value;
  final List<String> options;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: AppTheme.label(context)),
        const SizedBox(height: 6),
        DropdownButtonFormField<String>(
          initialValue: value,
          isExpanded: true,
          decoration: const InputDecoration(
            contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          ),
          items: [
            for (final option in options)
              DropdownMenuItem(
                value: option,
                child: Text(option, overflow: TextOverflow.ellipsis),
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

/// The selected series as a proper bar chart, with the peak called out.
class _TrendChart extends StatelessWidget {
  const _TrendChart({required this.showTemperature});

  final bool showTemperature;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = AppTheme.muted(context);
    const points = MockData.trend;

    final values = [
      for (final p in points)
        showTemperature ? p.temperature : p.occupancy.toDouble(),
    ];
    final peak = values.reduce((a, b) => a > b ? a : b);
    final lowest = values.reduce((a, b) => a < b ? a : b);
    final average = values.reduce((a, b) => a + b) / values.length;
    final unit = showTemperature ? ' °C' : ' people';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        BarChart(
          data: [
            for (var i = 0; i < points.length; i++)
              BarDatum(
                // Hours only; the minutes are always :00 in this series.
                label: points[i].label.split(':').first,
                value: values[i],
                highlight: values[i] == peak,
              ),
          ],
          unit: unit,
          height: 200,
          highlightColor: showTemperature
              ? StatusLevel.warning.color(context)
              : theme.colorScheme.primary,
          // Occupancy is a count, so zero is a meaningful floor; temperature
          // is not, and plotting it from zero would flatten the whole series.
          baselineAtZero: !showTemperature,
        ),
        const SizedBox(height: 14),
        Divider(height: 1, color: AppTheme.line(context)),
        const SizedBox(height: 12),
        Row(
          children: [
            _Figure(
              label: 'Peak',
              value: showTemperature
                  ? '${peak.toStringAsFixed(1)} °C'
                  : peak.toStringAsFixed(0),
              color: showTemperature
                  ? StatusLevel.warning.color(context)
                  : theme.colorScheme.primary,
            ),
            _Figure(
              label: 'Average',
              value: showTemperature
                  ? '${average.toStringAsFixed(1)} °C'
                  : average.toStringAsFixed(1),
            ),
            _Figure(
              label: 'Lowest',
              value: showTemperature
                  ? '${lowest.toStringAsFixed(1)} °C'
                  : lowest.toStringAsFixed(0),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          showTemperature
              ? 'Hourly room temperature \u00b7 sample readings'
              : 'People counted each hour \u00b7 sample readings',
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
          Text(label.toUpperCase(), style: AppTheme.label(context)),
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

class _LogRow extends StatelessWidget {
  const _LogRow({required this.entry});

  final LogEntry entry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = AppTheme.muted(context);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 52,
            child: Text(
              entry.time,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Expanded(
            child: Text(
              entry.message,
              style: theme.textTheme.bodyMedium?.copyWith(color: muted),
            ),
          ),
        ],
      ),
    );
  }
}
