import 'package:flutter/material.dart';

import '../logic/timetable_csv.dart';
import '../models/lab_models.dart';
import '../theme/app_theme.dart';
import 'agenda_row.dart';

/// A timetable entry: start and end time on the left, the class and who
/// teaches it on the right, and a menu to edit or delete it.
///
/// The card stays white. Only a class that is on right now is outlined;
/// the stored status is not shown, because it does not know which day is
/// being looked at.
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
  });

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
    final cancelled = cancelReason != null;
    final code = entry.code ?? '';
    final who = [
      if (entry.lecturer.isNotEmpty) entry.lecturer,
      if (entry.group != null && entry.group!.isNotEmpty) entry.group!,
      if (entry.weeks != WeekPattern.every) entry.weeks.label,
    ].join(' · ');
    final hasMenu =
        onEdit != null ||
        onDelete != null ||
        onCancelDay != null ||
        onRestore != null;

    return AgendaRow(
      start: TimetableCsv.minutesOf(entry.startTime) ?? 0,
      end: TimetableCsv.minutesOf(entry.endTime) ?? 0,
      kind: cancelled ? AgendaKind.cancelled : AgendaKind.lesson,
      isNow: isNow && !cancelled,
      // Everything a person can do to a class, in one menu.
      trailing: hasMenu
          ? PopupMenuButton<VoidCallback>(
              tooltip: 'Class options',
              icon: Icon(Icons.more_vert, color: muted),
              onSelected: (action) => action(),
              itemBuilder: (_) => [
                if (onEdit != null)
                  PopupMenuItem(
                    value: onEdit,
                    child: const ListTile(
                      leading: Icon(Icons.edit_outlined),
                      title: Text('Edit'),
                    ),
                  ),
                if (!cancelled && onCancelDay != null)
                  PopupMenuItem(
                    value: onCancelDay,
                    child: const ListTile(
                      leading: Icon(Icons.event_busy_outlined),
                      title: Text('Cancel this day'),
                    ),
                  ),
                if (cancelled && onRestore != null)
                  PopupMenuItem(
                    value: onRestore,
                    child: const ListTile(
                      leading: Icon(Icons.undo),
                      title: Text('Undo the cancel'),
                    ),
                  ),
                if (onDelete != null)
                  PopupMenuItem(
                    value: onDelete,
                    child: const ListTile(
                      leading: Icon(Icons.delete_outline),
                      title: Text('Delete'),
                    ),
                  ),
              ],
            )
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (code.isNotEmpty)
            Text(
              code,
              style: theme.textTheme.labelMedium?.copyWith(
                color: cancelled ? muted : scheme.primary,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.5,
              ),
            ),
          Text(
            entry.subject,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
              color: cancelled ? muted : null,
              decoration: cancelled ? TextDecoration.lineThrough : null,
            ),
          ),
          if (who.isNotEmpty)
            Text(who, style: theme.textTheme.bodySmall?.copyWith(color: muted)),
          if (cancelReason case final reason?) ...[
            Text(
              reason.isEmpty
                  ? 'Cancelled this day'
                  : 'Cancelled this day: $reason',
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.error,
                fontWeight: FontWeight.w600,
              ),
            ),
            // Put back in one tap, without opening the menu.
            if (onRestore != null)
              TextButton(
                style: TextButton.styleFrom(
                  padding: EdgeInsets.zero,
                  alignment: Alignment.centerLeft,
                ),
                onPressed: onRestore,
                child: const Text('Undo'),
              ),
          ] else
            Text(
              'Cooling starts $preparationMinutes min before',
              style: theme.textTheme.bodySmall?.copyWith(color: muted),
            ),
        ],
      ),
    );
  }
}
