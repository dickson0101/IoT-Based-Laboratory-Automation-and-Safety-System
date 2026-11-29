import 'package:flutter/material.dart';

import '../models/lab_models.dart';
import '../theme/app_theme.dart';

/// A timetable entry: start and end time on the left, the class and who
/// teaches it on the right, and a menu to edit or delete it.
///
/// The card stays white. Only a class that is on right now gets the blue
/// "Now" label; the stored status is not shown, because it does not know
/// which day is being looked at.
class ScheduleCard extends StatelessWidget {
  const ScheduleCard({
    super.key,
    required this.entry,
    required this.preparationMinutes,
    this.isNow = false,
    this.onEdit,
    this.onDelete,
    this.cancelReason,
    this.onCancelDay,
    this.onRestore,
    this.onMove,
  });

  /// Moves the class to another free time, every week (staff).
  final VoidCallback? onMove;

  final ScheduleEntry entry;

  /// Set when this class does not happen on the day shown.
  final String? cancelReason;

  /// Cancels it for the day shown (staff).
  final VoidCallback? onCancelDay;

  /// Puts back a class cancelled for the day shown (staff).
  final VoidCallback? onRestore;
  final int preparationMinutes;

  /// True only for today's class that is on at this moment.
  final bool isNow;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final muted = AppTheme.muted(context);
    final who = [
      if (entry.lecturer.isNotEmpty) entry.lecturer,
      if (entry.group != null && entry.group!.isNotEmpty) entry.group!,
    ].join(' · ');

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 4, 14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Times, tabular so they line up down the day.
            SizedBox(
              width: MediaQuery.textScalerOf(context).scale(76),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    entry.startTime,
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: isNow ? scheme.primary : null,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    entry.endTime,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: muted,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (isNow)
                    Container(
                      margin: const EdgeInsets.only(bottom: 6),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.primary,
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        'Now',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  if (entry.code case final code? when code.isNotEmpty)
                    Text(
                      code,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: scheme.primary,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.5,
                      ),
                    ),
                  Text(
                    entry.subject,
                    style: theme.textTheme.titleSmall?.copyWith(
                      decoration: cancelReason == null
                          ? null
                          : TextDecoration.lineThrough,
                    ),
                  ),
                  if (who.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      who,
                      style: theme.textTheme.bodySmall?.copyWith(color: muted),
                    ),
                  ],
                  const SizedBox(height: 6),
                  if (cancelReason case final reason?) ...[
                    Text(
                      reason.isEmpty
                          ? 'Cancelled this day'
                          : 'Cancelled this day: $reason',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: scheme.error,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (onRestore != null)
                      TextButton(
                        style: TextButton.styleFrom(
                          padding: EdgeInsets.zero,
                          alignment: Alignment.centerLeft,
                        ),
                        onPressed: onRestore,
                        child: const Text('Undo'),
                      ),
                  ] else ...[
                    Text(
                      'Cooling starts $preparationMinutes min before',
                      style: theme.textTheme.bodySmall?.copyWith(color: muted),
                    ),
                    if (onCancelDay != null)
                      TextButton.icon(
                        style: TextButton.styleFrom(
                          padding: EdgeInsets.zero,
                          alignment: Alignment.centerLeft,
                        ),
                        onPressed: onCancelDay,
                        icon: const Icon(Icons.event_busy_outlined, size: 18),
                        label: const Text('Cancel this day'),
                      ),
                  ],
                ],
              ),
            ),
            // Stacked, so the class name keeps the width.
            Column(
              children: [
                if (onEdit != null)
                  IconButton(
                    onPressed: onEdit,
                    icon: const Icon(Icons.edit_outlined, size: 20),
                    tooltip: 'Edit',
                    color: muted,
                  ),
                if (onMove != null)
                  IconButton(
                    onPressed: onMove,
                    icon: const Icon(Icons.open_with, size: 20),
                    tooltip: 'Move',
                    color: muted,
                  ),
                if (onDelete != null)
                  IconButton(
                    onPressed: onDelete,
                    icon: const Icon(Icons.delete_outline, size: 20),
                    tooltip: 'Delete',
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
