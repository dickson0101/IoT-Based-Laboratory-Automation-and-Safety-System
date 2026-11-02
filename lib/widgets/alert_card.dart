import 'package:flutter/material.dart';

import '../models/lab_models.dart';
import '../theme/app_theme.dart';

/// One alert: what happened and when, plus the one thing to do about it.
///
/// The colour stripe and icon carry the severity, so there is no separate
/// label. Tapping anywhere opens the full details.
class AlertCard extends StatelessWidget {
  const AlertCard({
    super.key,
    required this.alert,
    required this.onViewDetails,
    required this.onAcknowledge,
  });

  final AlertItem alert;
  final VoidCallback onViewDetails;
  final VoidCallback onAcknowledge;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = AppTheme.muted(context);
    final open = !alert.acknowledged && !alert.resolved;
    // A handled alert steps back to grey so the open ones stand out.
    final color = open
        ? alert.level.color(context)
        : StatusLevel.offline.color(context);

    final handledText = alert.resolved
        ? 'Resolved'
        : 'Handled by ${alert.acknowledgedBy ?? 'a colleague'}';

    return Card(
      child: InkWell(
        onTap: onViewDetails,
        child: Container(
          decoration: BoxDecoration(
            border: Border(left: BorderSide(color: color, width: 5)),
          ),
          padding: const EdgeInsets.fromLTRB(14, 14, 10, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(alert.icon, size: 24, color: color),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          alert.title,
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: open ? null : muted,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          alert.timestamp,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right, size: 26, color: muted),
                ],
              ),
              const SizedBox(height: 12),
              if (open)
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: onAcknowledge,
                    style: FilledButton.styleFrom(
                      backgroundColor: color,
                      minimumSize: const Size.fromHeight(48),
                    ),
                    child: const Text('Acknowledge'),
                  ),
                )
              else
                Row(
                  children: [
                    Icon(
                      Icons.check_circle,
                      size: 20,
                      color: StatusLevel.normal.color(context),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        handledText,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: muted,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}
