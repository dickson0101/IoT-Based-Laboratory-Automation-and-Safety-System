import 'package:flutter/material.dart';

import '../logic/lab_time.dart';
import '../models/device_reading.dart';
import '../theme/app_theme.dart';

/// Lab minute of the day -> someone was in, from the minute records.
Map<int, bool> occupancyMinutes(List<DeviceReading> records) => {
  for (final r in records)
    LabTime.minuteOf(LabTime.wall(r.recordedAt)): r.radarPresent || r.pirMotion,
};

/// The stretch of the day a strip should cover: the opening hours, widened
/// to whole hours so every record and the time now are on it (a late
/// evening, or just after midnight, is never cut off).
(int, int) stripRange(
  Map<int, bool> minutes, {
  required int openFrom,
  required int openTo,
  required int now,
}) {
  var from = openFrom.clamp(0, 1439);
  var to = openTo.clamp(from + 60, 1440);
  for (final m in [...minutes.keys, now]) {
    if (m < from) from = m ~/ 60 * 60;
    if (m + 1 > to) to = ((m + 60) ~/ 60 * 60).clamp(0, 1440);
  }
  return (from, to);
}

/// "8:00", "12:00", "14:00".
String shortHour(int minute) => '${(minute ~/ 60) % 24}:00';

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
    return LayoutBuilder(
      builder: (context, c) {
        final w = c.maxWidth;
        double x(int minute) => (minute - from) / span * w;
        // Times far enough apart that two never touch.
        final every = [
          60,
          120,
          180,
          240,
          360,
          720,
        ].firstWhere((e) => e / span * w >= 56, orElse: () => 720);
        final labels = [
          for (var m = firstHour; m <= to; m += 60)
            if ((m - firstHour) % every == 0 && x(m) >= 14 && x(m) <= w - 14) m,
        ];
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
                    off: emptyColor(context),
                    none: AppTheme.line(context),
                    paper: scheme.surface,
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
    required this.paper,
    required this.tick,
  });

  final Map<int, bool> minutes;
  final int from, to;
  final int? now;
  final Color on, off, none, paper, tick;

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
    // No record: plain paper with light stripes, unlike "No", a solid grey.
    canvas.drawRect(Offset.zero & size, Paint()..color = paper);
    final stripe = Paint()
      ..color = none
      ..strokeWidth = 1.5;
    for (var x = -size.height; x < size.width; x += 7) {
      canvas.drawLine(
        Offset(x, size.height),
        Offset(x + size.height, 0),
        stripe,
      );
    }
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
    canvas.drawRRect(
      frame,
      Paint()
        ..color = none
        ..style = PaintingStyle.stroke,
    );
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
    Widget key(Color color, String text, {bool striped = false}) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 16,
          height: 16,
          decoration: BoxDecoration(
            color: color,
            border: Border.all(color: AppTheme.line(context)),
            borderRadius: BorderRadius.circular(3),
          ),
          child: striped
              ? CustomPaint(painter: _StripePainter(AppTheme.line(context)))
              : null,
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
        key(emptyColor(context), 'No, empty'),
        key(scheme.surface, 'No record', striped: true),
      ],
    );
  }
}

/// "Nobody in": a grey clearly darker than the card, so it never looks like
/// no record.
Color emptyColor(BuildContext context) =>
    AppTheme.muted(context).withValues(alpha: 0.35);

class _StripePainter extends CustomPainter {
  _StripePainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..strokeWidth = 1.5;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    for (var x = -size.height; x < size.width; x += 5) {
      canvas.drawLine(Offset(x, size.height), Offset(x + size.height, 0), p);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_StripePainter old) => old.color != color;
}
