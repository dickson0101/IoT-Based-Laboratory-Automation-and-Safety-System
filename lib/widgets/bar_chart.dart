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

  /// Null is an empty slot: nothing was recorded then.
  final double? value;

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
  // Wide enough for "2000" or "22.5" on one line; longer labels shrink.
  static const double _axisWidth = 46;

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

    final values = [for (final d in data) ?d.value];
    if (values.isEmpty) {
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
    // Many bars: numbers above each would overlap, and every label under
    // them too, so only every few are named.
    final crowded = data.length > 12;
    final labelEvery = (data.length / 7).ceil();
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

    // Whole numbers repeat ("30, 30, 29") or skip unevenly ("21, 23, 25, 26")
    // when a step between gridlines is not a whole number, so show one
    // decimal then.
    final step = span / tickCount;
    final tickDecimals = step < 1 || step != step.roundToDouble() ? 1 : 0;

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
        if (showValues && !crowded)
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
                          switch (datum.value) {
                            null => '',
                            final v => v.toStringAsFixed(
                              v.abs() >= 100 ? 0 : 1,
                            ),
                          },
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
                        // Never wrapped: "23.0" split over two lines read
                        // as "23." and "0".
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            (bottom + span * i / tickCount).toStringAsFixed(
                              tickDecimals,
                            ),
                            maxLines: 1,
                            softWrap: false,
                            style: axisStyle,
                          ),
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
                            child: switch (datum.value) {
                              // Left empty: a zero bar would look like a
                              // real reading.
                              null => Tooltip(
                                message: '${datum.label} · no records',
                                child: const SizedBox.expand(),
                              ),
                              final value => _Bar(
                                datum: datum,
                                value: value,
                                thin: crowded,
                                fraction: ((value - bottom) / span).clamp(
                                  0.0,
                                  1.0,
                                ),
                                unit: unit,
                                color: datum.highlight
                                    ? (highlightColor ?? scheme.primary)
                                    : (barColor ?? AppTheme.raised(context)),
                              ),
                            },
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
              for (var i = 0; i < data.length; i++)
                Expanded(
                  // OverflowBox: a thin column still shows its whole label,
                  // centred, and the skipped neighbours leave it room.
                  child: crowded
                      ? (i % labelEvery == 0
                            ? OverflowBox(
                                maxWidth: 60,
                                child: Center(
                                  child: Text(
                                    data[i].label,
                                    maxLines: 1,
                                    softWrap: false,
                                    style: axisStyle,
                                  ),
                                ),
                              )
                            : const SizedBox.shrink())
                      : Center(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(data[i].label, style: axisStyle),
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
    required this.value,
    required this.fraction,
    required this.unit,
    required this.color,
    this.thin = false,
  });

  final BarDatum datum;
  final double value;
  final double fraction;

  /// Less space between bars when there are many.
  final bool thin;
  final String unit;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: '${datum.label} · ${value.toStringAsFixed(1)}$unit',
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: thin ? 1 : 3),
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
