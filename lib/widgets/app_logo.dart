import 'package:flutter/material.dart';

/// The product mark: a house (the laboratory room) with a lab flask inside,
/// and a green dot for live monitoring.
///
/// Drawn in code rather than shipped as an image, so it stays sharp at any
/// size and follows the theme's accent colour.
class AppLogo extends StatelessWidget {
  const AppLogo({super.key, this.size = 64});

  final double size;

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return Semantics(
      label: 'Lab Monitoring System logo',
      image: true,
      child: SizedBox(
        width: size,
        height: size,
        child: CustomPaint(painter: _LogoPainter(primary)),
      ),
    );
  }
}

class _LogoPainter extends CustomPainter {
  _LogoPainter(this.primary);

  final Color primary;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    /// A path through points given as fractions of the canvas.
    Path polygon(List<(double, double)> points) {
      final path = Path()..moveTo(points.first.$1 * w, points.first.$2 * h);
      for (final (x, y) in points.skip(1)) {
        path.lineTo(x * w, y * h);
      }
      return path..close();
    }

    // --- House: a roof over a room ----------------------------------------
    final house = polygon([
      (0.50, 0.06),
      (0.96, 0.46),
      (0.86, 0.46),
      (0.86, 0.95),
      (0.14, 0.95),
      (0.14, 0.46),
      (0.04, 0.46),
    ]);
    final deep = Color.lerp(primary, Colors.black, 0.28)!;
    canvas.drawPath(
      house,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [primary, deep],
        ).createShader(Offset.zero & size),
    );

    // --- Flask, standing in the room --------------------------------------
    final flask = polygon([
      (0.44, 0.50),
      (0.44, 0.62),
      (0.30, 0.86),
      (0.70, 0.86),
      (0.56, 0.62),
      (0.56, 0.50),
    ]);
    canvas.drawPath(flask, Paint()..color = Colors.white);

    // Liquid in the lower part of the flask.
    canvas.save();
    canvas.clipPath(flask);
    canvas.drawRect(
      Rect.fromLTRB(0, 0.73 * h, w, h),
      Paint()..color = const Color(0xFF7DD3FC),
    );
    canvas.restore();

    // The flask's lip.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTRB(0.40 * w, 0.47 * h, 0.60 * w, 0.52 * h),
        Radius.circular(w * 0.025),
      ),
      Paint()..color = Colors.white,
    );

    // Bubbles, so it reads as a lab flask at a glance.
    final bubble = Paint()..color = Colors.white;
    canvas.drawCircle(Offset(0.46 * w, 0.80 * h), w * 0.028, bubble);
    canvas.drawCircle(Offset(0.55 * w, 0.77 * h), w * 0.02, bubble);

    // --- Live dot, beside the roof ----------------------------------------
    final dot = Offset(0.84 * w, 0.17 * h);
    canvas.drawCircle(dot, w * 0.11, Paint()..color = Colors.white);
    canvas.drawCircle(dot, w * 0.075, Paint()..color = const Color(0xFF22C55E));
  }

  @override
  bool shouldRepaint(_LogoPainter old) => old.primary != primary;
}
