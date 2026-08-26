import 'package:flutter/material.dart';

import '../models/lab_models.dart';
import '../theme/app_theme.dart';
import 'sensor_status_card.dart';

/// A timetable entry: time block on the left, subject and details on the
/// right, with edit and delete actions.
class ScheduleCard extends StatelessWidget {
  const ScheduleCard({
    super.key,
    required this.entry,
    required this.preparationMinutes,
    this.onEdit,
    this.onDelete,
  });

  final ScheduleEntry entry;
  final int preparationMinutes;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = AppTheme.muted(context);
    final ongoing = entry.status == ScheduleStatus.ongoing;

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Time block, tabular so start times line up down the day.
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
              decoration: BoxDecoration(
                color: ongoing
                    ? theme.colorScheme.primary.withValues(alpha: 0.10)
                    : AppTheme.chrome(context),
                borderRadius: BorderRadius.circular(11),
              ),
              child: Column(
                children: [
                  Text(
                    entry.startTime.replaceAll(' ', '\n'),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w600,
                      height: 1.25,
                      color: ongoing ? theme.colorScheme.primary : null,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(entry.subject, style: theme.textTheme.titleSmall),
                  const SizedBox(height: 4),
                  Text(
                    '${entry.timeRange}  ·  ${entry.lecturer}',
                    style: theme.textTheme.bodySmall?.copyWith(color: muted),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    entry.group == null
                        ? entry.room
                        : '${entry.room}  ·  ${entry.group}',
                    style: theme.textTheme.bodySmall?.copyWith(color: muted),
                  ),
                  const SizedBox(height: 9),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      StatusPill(
                        level: entry.status.level,
                        text: entry.status.label,
                      ),
                      if (entry.status != ScheduleStatus.completed)
                        Text(
                          'Prepared $preparationMinutes min early',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: muted,
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            Column(
              children: [
                if (onEdit != null)
                  IconButton(
                    onPressed: onEdit,
                    icon: const Icon(Icons.edit_outlined, size: 18),
                    tooltip: 'Edit',
                    visualDensity: VisualDensity.compact,
                    color: muted,
                  ),
                if (onDelete != null)
                  IconButton(
                    onPressed: onDelete,
                    icon: const Icon(Icons.delete_outline, size: 18),
                    tooltip: 'Delete',
                    visualDensity: VisualDensity.compact,
                    color: muted,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
