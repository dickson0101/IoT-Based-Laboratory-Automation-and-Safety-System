import 'dart:math';

import 'package:flutter/material.dart';

import '../logic/history_slots.dart';
import '../theme/app_theme.dart';

/// Bars for a whole day, hour or minute, all on screen at once. The highest
/// is in the full colour with its value on it. Touch a bar to see its value
/// and slide to the one you want; letting go opens it.
class SlotChart extends StatefulWidget {
  const SlotChart({
    super.key,
    required this.slots,
    required this.metric,
    required this.level,
    this.onOpen,
    this.height = 200,
  });

  final List<HistorySlot> slots;
  final HistoryMetric metric;
  final HistoryLevel level;

  /// Opens a bar; null when there is nothing under it.
  final ValueChanged<HistorySlot>? onOpen;
  final double height;

  @override
  State<SlotChart> createState() => _SlotChartState();
}

class _SlotChartState extends State<SlotChart> {
  /// The bar under the finger.
  int? _held;

  static const double _axis = 44, _top = 28;

  bool get _yesNo =>
      widget.metric == HistoryMetric.occupancy &&
      widget.level != HistoryLevel.day;

  @override
  void didUpdateWidget(SlotChart old) {
    super.didUpdateWidget(old);
    if (old.slots.first.start != widget.slots.first.start ||
        old.level != widget.level ||
        old.metric != widget.metric) {
      _held = null;
    }
  }

  /// The bar with a reading nearest to [x].
  int? _at(double x, double width) {
    final slots = widget.slots;
    final here = x / width * slots.length - 0.5;
    int? best;
    for (var i = 0; i < slots.length; i++) {
      if (slots[i].value == null) continue;
      if (best == null || (i - here).abs() < (best - here).abs()) best = i;
    }
    return best;
  }

  void _hold(double x, double width) {
    final i = _at(x, width);
    if (i != _held) setState(() => _held = i);
  }

  void _letGo() {
    final i = _held;
    final open = widget.onOpen;
    // Without anything under it the value simply stays.
    if (i == null || open == null) return;
    setState(() => _held = null);
    open(widget.slots[i]);
  }

  String _say(double v) => _yesNo
      ? (v > 0 ? 'Someone in' : 'Nobody in')
      : widget.metric == HistoryMetric.occupancy
      ? '${v.round()} min'
      : widget.metric.show(v);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final slots = widget.slots;
    final values = [for (final s in slots) ?s.value];
    final highest = values.reduce(max);
    final peak = slots.indexWhere((s) => s.value == highest);
    final scale = switch (widget.metric) {
      HistoryMetric.occupancy when _yesNo => const ValueScale(0, 1, 1),
      HistoryMetric.occupancy => const ValueScale(0, 60, 20),
      HistoryMetric.smoke => ValueScale.of(0, highest, 200),
      HistoryMetric.humidity => ValueScale.of(0, highest, 10),
      // From zero every temperature would look the same.
      HistoryMetric.temperature => ValueScale.of(
        max(0, values.reduce(min) - 1),
        highest,
        5,
      ),
    };
    final small = AppTheme.label(context).copyWith(
      fontSize: 12,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    // Nothing stands out when every bar is the same.
    final marked = _yesNo || highest == values.reduce(min) ? null : peak;
    final held = _held;
    final shown = held ?? marked;
    final from = slots.first.start;
    final span = widget.level.count * widget.level.seconds;
    final times = [
      for (var q = 0; q <= 4; q++)
        widget.level == HistoryLevel.minute
            ? '${q * 15} s'
            : clockOf(from + span * q ~/ 4),
    ];

    return LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth - _axis;
        final column = width / slots.length;
        double y(double v) =>
            _top +
            (1 - (v - scale.bottom) / (scale.top - scale.bottom)) *
                (widget.height - _top);
        return SizedBox(
          height: widget.height + 26,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              if (!_yesNo)
                for (final tick in scale.ticks)
                  Positioned(
                    left: 0,
                    width: _axis - 8,
                    top: y(tick) - 9,
                    height: 18,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Text(scale.label(tick), style: small),
                    ),
                  ),
              Positioned(
                left: _axis,
                top: 0,
                width: width,
                height: widget.height,
                child: Semantics(
                  label:
                      '${widget.metric.label} chart, highest '
                      '${_say(highest)} at ${clockOf(slots[peak].start)}',
                  child: MouseRegion(
                    onHover: (e) => _hold(e.localPosition.dx, width),
                    onExit: (_) => setState(() => _held = null),
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTapDown: (d) => _hold(d.localPosition.dx, width),
                      onTapUp: (_) => _letGo(),
                      onHorizontalDragUpdate: (d) =>
                          _hold(d.localPosition.dx, width),
                      onHorizontalDragEnd: (_) => _letGo(),
                      child: CustomPaint(
                        size: Size(width, widget.height),
                        painter: _BarsPainter(
                          tops: [
                            for (final s in slots)
                              s.value == null ? null : y(s.value!),
                          ],
                          ticks: [for (final t in scale.ticks) y(t)],
                          strong: held ?? marked,
                          full: scheme.primary,
                          light: Color.alphaBlend(
                            scheme.primary.withValues(alpha: 0.38),
                            scheme.surface,
                          ),
                          allFull: _yesNo,
                          grid: AppTheme.line(context),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (shown != null)
                Positioned(
                  left:
                      _axis +
                      (column * (shown + 0.5) - 80).clamp(
                        0,
                        max(0, width - 160),
                      ),
                  width: 160,
                  top: y(slots[shown].value!) - 24,
                  height: 20,
                  child: IgnorePointer(
                    child: Align(
                      alignment: Alignment(
                        ((column * (shown + 0.5) -
                                        (column * (shown + 0.5) - 80).clamp(
                                          0,
                                          max(0, width - 160),
                                        )) /
                                    80 -
                                1)
                            .clamp(-1, 1),
                        0,
                      ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          held == null
                              ? _say(slots[shown].value!)
                              : '${clockOf(slots[shown].start, seconds: widget.level == HistoryLevel.minute)}'
                                    '  ${_say(slots[shown].value!)}',
                          style: small.copyWith(
                            fontSize: 13,
                            color: scheme.onSurface,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              for (final (q, time) in times.indexed)
                Positioned(
                  left:
                      _axis +
                      switch (q) {
                        0 => 0,
                        4 => width - 48,
                        _ => width * q / 4 - 24,
                      },
                  width: 48,
                  top: widget.height + 6,
                  child: Text(
                    time,
                    textAlign: switch (q) {
                      0 => TextAlign.left,
                      4 => TextAlign.right,
                      _ => TextAlign.center,
                    },
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.visible,
                    style: small,
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// The value axis: round numbers around the readings.
class ValueScale {
  const ValueScale(this.bottom, this.top, this.step);

  /// [least] is the smallest span worth showing, so a steady room is not
  /// drawn as big changes.
  factory ValueScale.of(double low, double high, double least) {
    if (high - low < least) high = low + least;
    final rough = (high - low) / 4;
    final power = pow(10, (log(rough) / ln10).floor()).toDouble();
    final step = [1, 2, 5, 10].firstWhere((n) => n * power >= rough) * power;
    return ValueScale(
      (low / step).floor() * step,
      (high / step).ceil() * step,
      step,
    );
  }

  final double bottom, top, step;

  List<double> get ticks => [
    for (var i = 0; i <= ((top - bottom) / step).round(); i++)
      bottom + i * step,
  ];

  String label(double v) => v.toStringAsFixed(step < 1 ? 1 : 0);
}

class _BarsPainter extends CustomPainter {
  const _BarsPainter({
    required this.tops,
    required this.ticks,
    required this.strong,
    required this.full,
    required this.light,
    required this.allFull,
    required this.grid,
  });

  /// Where each bar ends; null for an empty place.
  final List<double?> tops;
  final List<double> ticks;
  final int? strong;
  final Color full, light, grid;
  final bool allFull;

  @override
  void paint(Canvas canvas, Size size) {
    final rule = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (final y in ticks) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), rule);
    }
    final column = size.width / tops.length;
    final gap = column > 8 ? 3.0 : 1.0;
    for (final (i, top) in tops.indexed) {
      if (top == null) continue;
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTRB(
            column * i + gap / 2,
            // At least a stub, so a low reading is not taken for none.
            min(top, size.height - 2),
            column * (i + 1) - gap / 2,
            size.height,
          ),
          topLeft: Radius.circular(column > 8 ? 3 : 1),
          topRight: Radius.circular(column > 8 ? 3 : 1),
        ),
        Paint()..color = allFull || i == strong ? full : light,
      );
    }
  }

  @override
  bool shouldRepaint(_BarsPainter old) => true;
}
