import 'package:flutter/material.dart';

import '../logic/lab_time.dart';
import '../theme/app_theme.dart';

/// What a row of the day is, which sets its colour and its label.
enum AgendaKind {
  lesson('Class', Icons.school_outlined),
  booking('Booked', Icons.event_available_outlined),
  cancelled('Cancelled', Icons.event_busy_outlined),
  request('Waiting', Icons.hourglass_empty),
  free('Free', Icons.check_circle_outline);

  const AgendaKind(this.label, this.icon);
  final String label;
  final IconData icon;

  Color color(BuildContext context) => switch (this) {
    AgendaKind.lesson => Theme.of(context).colorScheme.primary,
    AgendaKind.booking => const Color(0xFF7E57C2),
    AgendaKind.cancelled => AppTheme.muted(context),
    AgendaKind.request => const Color(0xFFB26A00),
    AgendaKind.free => const Color(0xFF2E7D32),
  };
}

/// One row of a day on Schedule, all alike so a busy day still reads as a
/// list: the times in a column on the left (24-hour, as the week's hour
/// lines), a coloured edge and a small label saying what it is, the
/// content, and one action on the right. The row on right now is outlined;
/// the red line on the week above already says "Now".
class AgendaRow extends StatelessWidget {
  const AgendaRow({
    super.key,
    required this.start,
    required this.end,
    required this.kind,
    required this.child,
    this.trailing,
    this.isNow = false,
  });

  /// Minutes of the day.
  final int start, end;
  final AgendaKind kind;
  final Widget child;
  final Widget? trailing;

  /// On right now: outlined.
  final bool isNow;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = kind.color(context);
    final muted = AppTheme.muted(context);
    final faded = kind == AgendaKind.cancelled;
    const figures = [FontFeature.tabularFigures()];
    return Card(
      clipBehavior: Clip.antiAlias,
      margin: EdgeInsets.zero,
      shape: isNow
          ? RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppTheme.radius),
              side: BorderSide(color: theme.colorScheme.primary, width: 1.5),
            )
          : null,
      child: Semantics(
        label: isNow ? 'On now' : null,
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(width: 5, color: color),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 12, 0, 12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Times, lined up down the day.
                      SizedBox(
                        width: MediaQuery.textScalerOf(context).scale(48),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              LabTime.hm(start),
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w800,
                                color: faded ? muted : null,
                                fontFeatures: figures,
                              ),
                            ),
                            Text(
                              LabTime.hm(end),
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: muted,
                                fontFeatures: figures,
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
                            _Chip(
                              icon: kind.icon,
                              text: kind.label,
                              color: color,
                            ),
                            const SizedBox(height: 6),
                            child,
                          ],
                        ),
                      ),
                      ?trailing,
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.icon, required this.text, required this.color});

  final IconData icon;
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: color,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
