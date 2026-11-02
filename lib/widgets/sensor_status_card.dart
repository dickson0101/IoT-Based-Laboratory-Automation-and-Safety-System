import 'package:flutter/material.dart';

import '../models/lab_models.dart';
import '../theme/app_theme.dart';
import 'ui_kit.dart';

/// A single environment reading: label, value with unit, status dot, and a
/// short history so the number reads as a trend rather than a snapshot.
///
/// The sparkline shows the shape of the day but not its numbers, so the tile
/// is tappable: [onTap] opens the reading in full.
class SensorStatusCard extends StatelessWidget {
  const SensorStatusCard({
    super.key,
    required this.reading,
    this.history,
    this.onTap,
  });

  final SensorReading reading;

  /// Normalised 0..1 recent values. Omitted when there is no history to show.
  final List<double>? history;

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = AppTheme.muted(context);
    final spark = history;
    final hue = AppTheme.sensorHue(context, reading.label);

    return Material(
      color: theme.colorScheme.surface,
      borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: hue.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Icon(reading.icon, size: 18, color: hue),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      reading.label,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: muted,
                        fontWeight: FontWeight.w600,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  // A quiet affordance, so the tile reads as openable.
                  if (onTap != null)
                    Icon(Icons.chevron_right, size: 15, color: muted),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Text(
                            reading.value,
                            // Tabular figures keep a column of readings aligned.
                            style: theme.textTheme.titleLarge?.copyWith(
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                          if (reading.unit.isNotEmpty) ...[
                            const SizedBox(width: 3),
                            Text(
                              reading.unit,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: muted,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: reading.status.color(context),
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                ],
              ),
              // The band is reserved whether or not this reading has a
              // recorded history, so a tile without one is the same height as
              // its neighbour instead of leaving a hole in the row.
              const SizedBox(height: 10),
              SizedBox(
                height: 20,
                child: spark == null
                    ? null
                    : BarSpark(
                        values: spark,
                        height: 20,
                        currentIndex: spark.length - 1,
                        currentColor: hue,
                        gap: 2.5,
                        barColor: hue.withValues(alpha: 0.22),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Status chip: a coloured dot and label on a low-alpha wash of the same hue.
class StatusPill extends StatelessWidget {
  const StatusPill({super.key, required this.level, this.text});

  final StatusLevel level;
  final String? text;

  @override
  Widget build(BuildContext context) {
    final color = level.color(context);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: level.surface(context),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(
            text ?? level.label,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
