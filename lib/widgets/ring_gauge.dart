import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// A large circular gauge: the room's headline reading.
///
/// The arc is swept from a start angle rather than drawn as a full circle, so
/// the gap at the bottom reads as a scale with two ends rather than a pie.
class RingGauge extends StatelessWidget {
  const RingGauge({
    super.key,
    required this.value,
    required this.min,
    required this.max,
    required this.label,
    required this.unit,
    this.caption,
    this.color,
    this.trackColor,
    this.size = 190,
    this.thickness = 14,
  });

  /// The value shown in the middle, in the same units as [min] and [max].
  final double value;
  final double min;
  final double max;

  /// The number rendered large, already formatted.
  final String label;
  final String unit;

  /// A short line under the number, e.g. what the reading means.
  final String? caption;

  final Color? color;
  final Color? trackColor;
  final double size;
  final double thickness;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final muted = AppTheme.muted(context);

    final span = max - min;
    final fraction = span <= 0 ? 0.0 : ((value - min) / span).clamp(0.0, 1.0);

    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          CustomPaint(
            size: Size.square(size),
            painter: _RingPainter(
              fraction: fraction,
              color: color ?? scheme.primary,
              track: trackColor ?? AppTheme.raised(context),
              thickness: thickness,
            ),
          ),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Inside a fixed-diameter ring, so the value has to shrink to
              // fit rather than overflow when the text scale is turned up.
              SizedBox(
                width: size * 0.72,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Text(
                        label,
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontSize: size * 0.26,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -1.5,
                          height: 1,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      if (unit.isNotEmpty)
                        Padding(
                          padding: EdgeInsets.only(top: size * 0.05, left: 2),
                          child: Text(
                            unit,
                            style: theme.textTheme.titleSmall?.copyWith(
                              color: muted,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              if (caption != null) ...[
                const SizedBox(height: 6),
                SizedBox(
                  width: size * 0.62,
                  child: Text(
                    caption!,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(color: muted),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter({
    required this.fraction,
    required this.color,
    required this.track,
    required this.thickness,
  });

  final double fraction;
  final Color color;
  final Color track;
  final double thickness;

  /// Leaves a gap at the bottom so the arc has a visible start and end.
  static const double _startAngle = math.pi * 0.75;
  static const double _sweep = math.pi * 1.5;

  @override
  void paint(Canvas canvas, Size size) {
    final rect =
        Offset(thickness / 2, thickness / 2) &
        Size(size.width - thickness, size.height - thickness);

    final trackPaint = Paint()
      ..color = track
      ..strokeWidth = thickness
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    canvas.drawArc(rect, _startAngle, _sweep, false, trackPaint);

    if (fraction <= 0) return;

    final valuePaint = Paint()
      ..color = color
      ..strokeWidth = thickness
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    canvas.drawArc(rect, _startAngle, _sweep * fraction, false, valuePaint);
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.fraction != fraction ||
      old.color != color ||
      old.track != track ||
      old.thickness != thickness;
}
