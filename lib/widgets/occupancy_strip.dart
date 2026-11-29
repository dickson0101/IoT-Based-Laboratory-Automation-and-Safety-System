import 'package:flutter/material.dart';

import '../logic/lab_time.dart';
import '../models/device_reading.dart';
import '../theme/app_theme.dart';

/// Lab minute of the day -> someone was in, from the minute records.
Map<int, bool> occupancyMinutes(List<DeviceReading> records) => {
  for (final r in records)
    LabTime.minuteOf(LabTime.wall(r.recordedAt)): r.radarPresent || r.pirMotion,
};

/// "8am", "12pm", "2pm".
String shortHour(int minute) {
  final h = (minute ~/ 60) % 24;
  final h12 = h % 12 == 0 ? 12 : h % 12;
  return '$h12${h < 12 ? 'am' : 'pm'}';
}

/// Someone in or not, minute by minute, as one bar: coloured when someone
/// was in, grey when empty, blank with no record. Hour ticks, with a time
/// every two hours (every hour when the stretch is short).
class OccupancyStrip extends StatelessWidget {
  const OccupancyStrip({
    super.key,
    required this.minutes,
    required this.from,
    required this.to,
    this.now,
    this.height = 30,
  });

  final Map<int, bool> minutes;

  /// Minutes of the day the bar covers.
  final int from, to;

  /// Draws a red "now" line.
  final int? now;
  final double height;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final span = (to - from).clamp(1, 1440);
    final firstHour = (from + 59) ~/ 60 * 60;
    final every = span <= 6 * 60 ? 60 : 120;
    final labels = [
      for (var m = firstHour; m <= to; m += 60)
        if ((m - firstHour) % every == 0) m,
    ];
    return LayoutBuilder(
      builder: (context, c) {
        final w = c.maxWidth;
        double x(int minute) => (minute - from) / span * w;
        return SizedBox(
          height: height + 26,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: height,
                child: CustomPaint(
                  painter: _StripPainter(
                    minutes: minutes,
                    from: from,
                    to: to,
                    now: now,
                    on: scheme.primary,
                    off: AppTheme.raised(context),
                    none: AppTheme.line(context),
                    tick: AppTheme.muted(context),
                  ),
                ),
              ),
              for (final m in labels)
                Positioned(
                  top: height + 6,
                  left: (x(m) - 22).clamp(0, w - 44),
                  width: 44,
                  child: Text(
                    shortHour(m),
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.visible,
                    style: AppTheme.label(context).copyWith(fontSize: 12),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _StripPainter extends CustomPainter {
  _StripPainter({
    required this.minutes,
    required this.from,
    required this.to,
    required this.now,
    required this.on,
    required this.off,
    required this.none,
    required this.tick,
  });

  final Map<int, bool> minutes;
  final int from, to;
  final int? now;
  final Color on, off, none, tick;

  @override
  void paint(Canvas canvas, Size size) {
    final span = (to - from).clamp(1, 1440).toDouble();
    final width = size.width / span;
    final frame = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(6),
    );
    canvas.save();
    canvas.clipRRect(frame);
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = none.withValues(alpha: 0.35),
    );
    for (var m = from; m < to; m++) {
      final state = minutes[m];
      if (state == null) continue;
      canvas.drawRect(
        Rect.fromLTWH((m - from) * width, 0, width + 0.6, size.height),
        Paint()..color = state ? on : off,
      );
    }
    final n = now;
    if (n != null && n > from && n < to) {
      canvas.drawRect(
        Rect.fromLTWH((n - from) * width - 1, 0, 2, size.height),
        Paint()..color = const Color(0xFFE0533D),
      );
    }
    canvas.restore();
    // Hour ticks under the bar.
    final tickPaint = Paint()
      ..color = tick.withValues(alpha: 0.6)
      ..strokeWidth = 1;
    for (var m = (from + 59) ~/ 60 * 60; m <= to; m += 60) {
      final x = (m - from) * width;
      canvas.drawLine(
        Offset(x, size.height),
        Offset(x, size.height + 5),
        tickPaint,
      );
    }
  }

  @override
  bool shouldRepaint(_StripPainter old) =>
      old.minutes != minutes || old.now != now || old.on != on;
}

/// The colour key under a strip.
class OccupancyKey extends StatelessWidget {
  const OccupancyKey({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget key(Color color, String text) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 14,
          height: 14,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(3),
          ),
        ),
        const SizedBox(width: 6),
        Flexible(child: Text(text, style: AppTheme.label(context))),
      ],
    );
    return Wrap(
      spacing: 16,
      runSpacing: 6,
      children: [
        key(scheme.primary, 'Yes, someone in'),
        key(AppTheme.raised(context), 'No'),
        key(AppTheme.line(context).withValues(alpha: 0.35), 'No record'),
      ],
    );
  }
}
