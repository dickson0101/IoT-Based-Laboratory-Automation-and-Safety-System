import 'package:flutter/material.dart';

import '../models/lab_models.dart';
import '../theme/app_theme.dart';
import 'sensor_status_card.dart';

/// The picture area of a camera.
///
/// There is no video pipeline in this prototype, so this deliberately does not
/// imitate a photograph. It draws an empty frame and says in words what the
/// lens covers and why there is no picture — a convincing fake image would make
/// the demo lie about what the system can currently do.
class CameraSurface extends StatelessWidget {
  const CameraSurface({
    super.key,
    required this.feed,
    this.aspectRatio = 16 / 10,
    this.compact = false,
  });

  final CameraFeed feed;
  final double aspectRatio;

  /// Drops the caption lines when the surface is small.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final live = feed.isLive;

    // A dark plate in both themes: a camera view is a window, not a card.
    final plate = isDark ? const Color(0xFF0A0C0F) : const Color(0xFF13171D);
    final onPlate = Colors.white.withValues(alpha: live ? 0.62 : 0.40);

    return ClipRRect(
      borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
      child: AspectRatio(
        aspectRatio: aspectRatio,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: plate),
            // Faint grid so the empty frame still reads as a viewport.
            CustomPaint(
              painter: _ViewfinderPainter(
                color: Colors.white.withValues(alpha: live ? 0.07 : 0.04),
              ),
            ),
            Center(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      live
                          ? Icons.videocam_outlined
                          : Icons.videocam_off_outlined,
                      size: compact ? 22 : 28,
                      color: onPlate,
                    ),
                    if (!compact) ...[
                      const SizedBox(height: 10),
                      Text(
                        live
                            ? 'Live view unavailable in demo'
                            : 'Camera offline',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: onPlate,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        live ? feed.zone : 'Last frame ${feed.lastFrame}',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: Colors.white.withValues(alpha: 0.34),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            // Live badge, top-left, as on a real viewfinder.
            Positioned(
              top: 9,
              left: 9,
              child: _PlateBadge(
                color: feed.state.level.color(context),
                label: feed.state.label.toUpperCase(),
                pulsing: live,
              ),
            ),
            if (!compact)
              Positioned(
                bottom: 9,
                right: 10,
                child: Text(
                  live
                      ? '${feed.resolution} · ${feed.framesPerSecond} fps'
                      : '--',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: Colors.white.withValues(alpha: 0.36),
                    fontSize: 11,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Small status badge drawn over the camera plate.
class _PlateBadge extends StatefulWidget {
  const _PlateBadge({
    required this.color,
    required this.label,
    required this.pulsing,
  });

  final Color color;
  final String label;
  final bool pulsing;

  @override
  State<_PlateBadge> createState() => _PlateBadgeState();
}

class _PlateBadgeState extends State<_PlateBadge>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );

  @override
  void initState() {
    super.initState();
    if (widget.pulsing) _controller.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(_PlateBadge old) {
    super.didUpdateWidget(old);
    if (widget.pulsing && !_controller.isAnimating) {
      _controller.repeat(reverse: true);
    } else if (!widget.pulsing && _controller.isAnimating) {
      _controller.stop();
      _controller.value = 1;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          // The dot breathes only while the feed is live, so motion always
          // means the same thing.
          FadeTransition(
            opacity: widget.pulsing
                ? Tween<double>(begin: 0.35, end: 1).animate(_controller)
                : const AlwaysStoppedAnimation(1),
            child: Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                color: widget.color,
                shape: BoxShape.circle,
              ),
            ),
          ),
          const SizedBox(width: 6),
          Text(
            widget.label,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.9,
              color: widget.color,
            ),
          ),
        ],
      ),
    );
  }
}

/// Corner marks and a centre cross, drawn faintly behind the caption.
class _ViewfinderPainter extends CustomPainter {
  const _ViewfinderPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1
      ..style = PaintingStyle.stroke;

    const inset = 12.0;
    final arm = size.width * 0.07;

    // Four corner brackets.
    for (final corner in [
      (Offset(inset, inset), 1.0, 1.0),
      (Offset(size.width - inset, inset), -1.0, 1.0),
      (Offset(inset, size.height - inset), 1.0, -1.0),
      (Offset(size.width - inset, size.height - inset), -1.0, -1.0),
    ]) {
      final (origin, dx, dy) = corner;
      canvas.drawLine(origin, origin.translate(arm * dx, 0), paint);
      canvas.drawLine(origin, origin.translate(0, arm * dy), paint);
    }
  }

  @override
  bool shouldRepaint(_ViewfinderPainter old) => old.color != color;
}

/// A camera with its name, coverage, and state — the card used in lists.
class CameraCard extends StatelessWidget {
  const CameraCard({
    super.key,
    required this.feed,
    this.onTap,
    this.showFooter = true,
  });

  final CameraFeed feed;
  final VoidCallback? onTap;
  final bool showFooter;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = AppTheme.muted(context);

    return Card(
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CameraSurface(feed: feed),
              if (showFooter) ...[
                const SizedBox(height: 11),
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 0, 4, 3),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(feed.name, style: theme.textTheme.titleSmall),
                            const SizedBox(height: 2),
                            Text(
                              '${feed.zone} · ${feed.lastFrame}',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: muted,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      StatusPill(
                        level: feed.state.level,
                        text: feed.state.label,
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// A camera as a small square thumbnail, for a row of them.
///
/// Tapping opens the full view: the dashboard should say a camera exists and
/// is healthy without spending a third of the screen proving it.
class CameraThumb extends StatelessWidget {
  const CameraThumb({super.key, required this.feed, this.onTap});

  final CameraFeed feed;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = AppTheme.muted(context);

    return Material(
      color: theme.colorScheme.surface,
      borderRadius: BorderRadius.circular(AppTheme.radius),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              CameraSurface(feed: feed, aspectRatio: 4 / 3, compact: true),
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.fromLTRB(3, 0, 3, 2),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      feed.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontSize: 13,
                        color: feed.isLive ? null : muted,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      feed.isLive ? feed.lastFrame : feed.state.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: feed.state.level.color(context),
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
