import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// One column of a [BarChart].
class BarDatum {
  const BarDatum({
    required this.label,
    required this.value,
    this.highlight = false,
  });

  /// Shown on the x axis.
  final String label;

  final double value;

  /// Drawn in the highlight colour — the peak, typically.
  final bool highlight;
}

/// A bar chart with a labelled value axis and gridlines.
///
/// Laid out as three fixed bands — value labels, the plot, then the x axis —
/// so the plot always has a real height to divide between the bars. An earlier
/// version nested the bars in an unconstrained Row, which silently collapsed
/// every bar to nothing and left only the numbers floating above an empty grid.
class BarChart extends StatelessWidget {
  const BarChart({
    super.key,
    required this.data,
    required this.unit,
    this.height = 190,
    this.tickCount = 4,
    this.barColor,
    this.highlightColor,
    this.showValues = true,
    this.baselineAtZero = false,
    this.xAxisTitle,
    this.yAxisTitle,
  });

  /// Says what the labels under the bars are, e.g. "Hour of the day".
  final String? xAxisTitle;

  /// Says what the numbers on the left are, e.g. "°C".
  final String? yAxisTitle;

  final List<BarDatum> data;

  /// Appended to the tooltip, e.g. " °C".
  final String unit;

  /// Height of the plot area, excluding the value row and the axis labels.
  final double height;

  /// How many gridline intervals to draw.
  final int tickCount;

  final Color? barColor;
  final Color? highlightColor;

  /// Prints each bar's value above the plot.
  final bool showValues;

  /// Starts the value axis at zero. Off by default because a temperature
  /// range of 23-30 °C plotted from zero is a row of near-identical bars that
  /// hides the variation the chart exists to show.
  final bool baselineAtZero;

  static const double _valueRow = 18;
  static const double _axisRow = 20;
  static const double _axisWidth = 34;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = AppTheme.muted(context);
    final scheme = theme.colorScheme;

    if (data.isEmpty) {
      return SizedBox(
        height: height,
        child: Center(
          child: Text(
            'No readings for this range.',
            style: theme.textTheme.bodySmall?.copyWith(color: muted),
          ),
        ),
      );
    }

    final values = data.map((d) => d.value).toList();
    final rawMax = values.reduce((a, b) => a > b ? a : b);
    final rawMin = values.reduce((a, b) => a < b ? a : b);
    final range = rawMax - rawMin;

    // Pad the top so the tallest bar is not flush with the frame, and drop the
    // floor below the smallest reading so it still has a visible bar.
    final top = (rawMax + (range == 0 ? 1 : range * 0.15)).ceilToDouble();
    final rawBottom = baselineAtZero
        ? 0.0
        : (rawMin - (range == 0 ? 1 : range * 0.25)).floorToDouble();
    final bottom = rawBottom < 0 ? 0.0 : rawBottom;
    final span = (top - bottom) <= 0 ? 1.0 : top - bottom;

    // Whole numbers repeat ("30, 30, 29") when the range is small, so show one
    // decimal whenever a step between gridlines is less than one unit.
    final tickDecimals = span / tickCount < 1 ? 1 : 0;

    final axisStyle = theme.textTheme.bodySmall?.copyWith(
      color: muted,
      fontSize: 13,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (yAxisTitle != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(
              yAxisTitle!,
              style: axisStyle?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
        // --- value labels, above the plot so they never steal its height ---
        if (showValues)
          SizedBox(
            height: _valueRow,
            child: Row(
              children: [
                const SizedBox(width: _axisWidth),
                for (final datum in data)
                  Expanded(
                    child: Center(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          datum.value.toStringAsFixed(
                            datum.value.abs() >= 100 ? 0 : 1,
                          ),
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontSize: 13,
                            fontWeight: datum.highlight
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: datum.highlight
                                ? (highlightColor ?? scheme.primary)
                                : scheme.onSurface,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),

        // --- the plot: a fixed height the bars divide between them ---
        SizedBox(
          height: height,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: _axisWidth,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (var i = tickCount; i >= 0; i--)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: Text(
                          (bottom + span * i / tickCount).toStringAsFixed(
                            tickDecimals,
                          ),
                          style: axisStyle,
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    // Gridlines, from the same ticks as the axis labels.
                    Column(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        for (var i = 0; i <= tickCount; i++)
                          Container(
                            height: 1,
                            color: i == tickCount
                                ? muted.withValues(alpha: 0.35)
                                : AppTheme.line(context),
                          ),
                      ],
                    ),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        for (final datum in data)
                          Expanded(
                            child: _Bar(
                              datum: datum,
                              fraction: ((datum.value - bottom) / span).clamp(
                                0.0,
                                1.0,
                              ),
                              unit: unit,
                              color: datum.highlight
                                  ? (highlightColor ?? scheme.primary)
                                  : (barColor ?? AppTheme.raised(context)),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),

        // --- x axis ---
        SizedBox(
          height: _axisRow,
          child: Row(
            children: [
              const SizedBox(width: _axisWidth),
              for (final datum in data)
                Expanded(
                  child: Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(datum.label, style: axisStyle),
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (xAxisTitle != null)
          Padding(
            padding: const EdgeInsets.only(left: _axisWidth, top: 2),
            child: Center(
              child: Text(
                xAxisTitle!,
                style: axisStyle?.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
          ),
      ],
    );
  }
}

/// One bar, sized as a fraction of the plot height it is given.
class _Bar extends StatelessWidget {
  const _Bar({
    required this.datum,
    required this.fraction,
    required this.unit,
    required this.color,
  });

  final BarDatum datum;
  final double fraction;
  final String unit;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: '${datum.label} · ${datum.value.toStringAsFixed(1)}$unit',
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3),
        child: FractionallySizedBox(
          alignment: Alignment.bottomCenter,
          // A floor so a zero reading is still a visible stub rather than an
          // invisible gap in the series.
          heightFactor: fraction.clamp(0.015, 1.0),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: color,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(4),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
