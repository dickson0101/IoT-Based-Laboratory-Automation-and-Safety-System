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
/// Every bar gets at least [minBarWidth], so its number and its time stay
/// readable. When they do not all fit, the bars scroll sideways while the
/// value axis stays where it is.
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
    this.minBarWidth = 44,
    this.onTap,
    this.startAtEnd = false,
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

  /// Prints each bar's value above it.
  final bool showValues;

  /// Starts the value axis at zero. Off by default because a temperature
  /// range of 23-30 °C plotted from zero is a row of near-identical bars that
  /// hides the variation the chart exists to show.
  final bool baselineAtZero;

  /// The narrowest a bar's column may be before the chart scrolls.
  final double minBarWidth;

  /// A bar (or an empty slot) was tapped: its index in [data].
  final ValueChanged<int>? onTap;

  /// Scrolled to the newest bars at first, e.g. for today.
  final bool startAtEnd;

  static const double _valueRow = 20;
  static const double _axisRow = 24;
  // Wide enough for "2000" or "22.5" on one line; longer labels shrink.
  static const double _axisWidth = 46;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = AppTheme.muted(context);
    final scheme = theme.colorScheme;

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

    final valueAxis = SizedBox(
      width: _axisWidth,
      height: height,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var i = tickCount; i >= 0; i--)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              // Never wrapped: "23.0" split over two lines read as "23." and "0".
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  (bottom + span * i / tickCount).toStringAsFixed(tickDecimals),
                  maxLines: 1,
                  softWrap: false,
                  style: axisStyle,
                ),
              ),
            ),
        ],
      ),
    );

    Widget bars(double columnWidth) => SizedBox(
      width: columnWidth * data.length,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (showValues)
            SizedBox(
              height: _valueRow,
              child: Row(
                children: [
                  for (final d in data)
                    SizedBox(
                      width: columnWidth,
                      child: Center(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            switch (d.value) {
                              null => '',
                              final v => v.toStringAsFixed(
                                v.abs() >= 100 ? 0 : 1,
                              ),
                            },
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontSize: 13,
                              fontWeight: d.highlight
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              color: d.highlight
                                  ? (highlightColor ?? scheme.primary)
                                  : scheme.onSurface,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          SizedBox(
            height: height,
            child: Stack(
              children: [
                // Gridlines, from the same ticks as the axis labels.
                Positioned.fill(
                  child: Column(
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
                ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (var i = 0; i < data.length; i++)
                      SizedBox(
                        width: columnWidth,
                        height: height,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: onTap == null ? null : () => onTap!(i),
                          child: switch (data[i].value) {
                            // Left empty: a zero bar would look like a
                            // real reading.
                            null => Tooltip(
                              message: '${data[i].label} · no records',
                              child: const SizedBox.expand(),
                            ),
                            final value => _Bar(
                              datum: data[i],
                              value: value,
                              fraction: ((value - bottom) / span).clamp(
                                0.0,
                                1.0,
                              ),
                              unit: unit,
                              color: data[i].highlight
                                  ? (highlightColor ?? scheme.primary)
                                  : (barColor ?? AppTheme.raised(context)),
                            ),
                          },
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          SizedBox(
            height: _axisRow,
            child: Row(
              children: [
                for (final d in data)
                  SizedBox(
                    width: columnWidth,
                    child: Center(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(d.label, style: axisStyle),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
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
        LayoutBuilder(
          builder: (context, constraints) {
            final room = constraints.maxWidth - _axisWidth;
            final fits = room / data.length >= minBarWidth;
            final columnWidth = fits ? room / data.length : minBarWidth;
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: EdgeInsets.only(top: showValues ? _valueRow : 0),
                  child: valueAxis,
                ),
                Expanded(
                  child: fits
                      ? bars(columnWidth)
                      : _Sideways(
                          startAtEnd: startAtEnd,
                          child: bars(columnWidth),
                        ),
                ),
              ],
            );
          },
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

/// Bars wider than the screen: swipe sideways, with a bar to show where.
class _Sideways extends StatefulWidget {
  const _Sideways({required this.child, required this.startAtEnd});

  final Widget child;
  final bool startAtEnd;

  @override
  State<_Sideways> createState() => _SidewaysState();
}

class _SidewaysState extends State<_Sideways> {
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    if (widget.startAtEnd) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) {
          _scroll.jumpTo(_scroll.position.maxScrollExtent);
        }
      });
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scrollbar(
      controller: _scroll,
      thumbVisibility: true,
      child: SingleChildScrollView(
        controller: _scroll,
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.only(bottom: 10),
        child: widget.child,
      ),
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
  });

  final BarDatum datum;
  final double value;
  final double fraction;
  final String unit;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: '${datum.label} · ${value.toStringAsFixed(1)}$unit',
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 5),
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
