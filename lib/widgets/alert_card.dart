import 'package:flutter/material.dart';

import '../models/lab_models.dart';
import '../theme/app_theme.dart';
import 'sensor_status_card.dart';

/// One alert row: severity mark, title, description, and actions.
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
    final color = alert.level.color(context);
    final canAcknowledge = !alert.acknowledged && !alert.resolved;

    return Card(
      child: InkWell(
        onTap: onViewDetails,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: alert.level.surface(context),
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: Icon(alert.icon, size: 17, color: color),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(alert.title, style: theme.textTheme.titleSmall),
                        const SizedBox(height: 4),
                        Text(
                          alert.description,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Padding(
                padding: const EdgeInsets.only(left: 44),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    StatusPill(level: alert.level, text: alert.statusLabel),
                    Text(
                      alert.timestamp,
                      style: theme.textTheme.bodySmall?.copyWith(color: muted),
                    ),
                    // Naming who owns the alert is the point of acknowledging.
                    if (alert.acknowledgedBy != null)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.person_outline, size: 13, color: muted),
                          const SizedBox(width: 4),
                          Text(
                            'Handled by ${alert.acknowledgedBy}',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: muted,
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              // Wrap so both actions stay reachable at large text sizes.
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const SizedBox(width: 36),
                  TextButton(
                    onPressed: onViewDetails,
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 6,
                      ),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: const Text('Details'),
                  ),
                  if (canAcknowledge) ...[
                    const SizedBox(width: 4),
                    TextButton(
                      onPressed: onAcknowledge,
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 6,
                        ),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: const Text('Acknowledge'),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
