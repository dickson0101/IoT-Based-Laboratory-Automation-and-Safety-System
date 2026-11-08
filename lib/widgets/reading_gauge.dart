import 'package:flutter/material.dart';

import '../models/device_reading.dart';
import '../models/lab_models.dart';
import '../theme/app_theme.dart';

/// One stretch of a reading's scale and how serious it is.
class GaugeZone {
  const GaugeZone(this.from, this.to, this.level);

  final double from;
  final double to;
  final StatusLevel level;
}

/// A reading as a card: icon, trend, and the number.
///
/// The zones are the thresholds the administrator set; they are not drawn,
/// but decide the number's colour, so a reading past a limit turns amber or
/// red. The badge says which way it moved over the last minute.
class ReadingTile extends StatelessWidget {
  const ReadingTile({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    required this.unit,
    this.min = 0,
    this.max = 1,
    this.zones = const [],
    this.position,
    this.trend,
    this.caption,
    this.status,
    this.onTap,
  });

  /// Overrides the level worked out from [position], for a reading shown as
  /// a word (smoke "Detected" before the board reports a voltage).
  final StatusLevel? status;

  final IconData icon;
  final String label;

  /// Shown as is, so it can be a number or a word such as "Normal".
  final String value;
  final String unit;

  final double min;
  final double max;

  /// Empty for a reading with no scale, such as occupancy.
  final List<GaugeZone> zones;

  /// Where the dot goes on the scale; null hides it.
  final double? position;
  final ReadingTrend? trend;

  /// Shown instead of a scale when there are no zones.
  final String? caption;
  final VoidCallback? onTap;

  StatusLevel get level {
    if (status case final s?) return s;
    final p = position;
    if (p == null || zones.isEmpty) return StatusLevel.normal;
    for (final zone in zones) {
      if (p >= zone.from && p < zone.to) return zone.level;
    }
    return p < min ? zones.first.level : zones.last.level;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = AppTheme.muted(context);
    final current = level;
    final statusColor = current.color(context);

    return Card(
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: AppTheme.raised(context),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(icon, size: 21),
                  ),
                  const Spacer(),
                  if (trend case final t?) _TrendBadge(trend: t),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(color: muted),
              ),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text.rich(
                  TextSpan(
                    text: value,
                    children: [
                      TextSpan(
                        text: unit,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                  style: TextStyle(
                    fontSize: 28,
                    height: 1.2,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.6,
                    color: current == StatusLevel.normal
                        ? theme.colorScheme.onSurface
                        : statusColor,
                  ),
                ),
              ),
              if (caption != null) ...[
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: AppTheme.raised(context),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    caption!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontSize: 13,
                      color: muted,
                    ),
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

/// Which way the reading moved over the last minute, as a small pill.
class _TrendBadge extends StatelessWidget {
  const _TrendBadge({required this.trend});

  final ReadingTrend trend;

  @override
  Widget build(BuildContext context) {
    final (IconData icon, String text) = switch (trend) {
      ReadingTrend.rising => (Icons.north_east, 'Rising'),
      ReadingTrend.falling => (Icons.south_east, 'Falling'),
      ReadingTrend.steady => (Icons.east, 'Steady'),
    };
    final muted = AppTheme.muted(context);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: AppTheme.raised(context),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: muted),
          const SizedBox(width: 3),
          Text(
            text,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: muted,
            ),
          ),
        ],
      ),
    );
  }
}
