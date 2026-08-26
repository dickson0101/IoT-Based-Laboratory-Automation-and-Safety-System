import 'package:flutter/material.dart';

import '../models/lab_models.dart';
import '../theme/app_theme.dart';

/// The dialog a critical alert opens on top of whatever you were doing.
///
/// This is what makes it safe to list alerts further down the dashboard: you
/// never have to be looking at the right screen to find out something is
/// wrong, because the app interrupts you.
class AlertInterrupt extends StatelessWidget {
  const AlertInterrupt({
    super.key,
    required this.alert,
    required this.onAcknowledge,
    required this.onViewCamera,
    required this.onDismiss,
  });

  final AlertItem alert;

  /// Null when the signed-in account may not take ownership of an alert.
  final VoidCallback? onAcknowledge;

  final VoidCallback onViewCamera;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = AppTheme.muted(context);
    final color = alert.level.color(context);

    return AlertDialog(
      icon: Container(
        width: 48,
        height: 48,
        decoration: BoxDecoration(
          color: alert.level.surface(context),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Icon(alert.icon, size: 24, color: color),
      ),
      title: Column(
        children: [
          Text(
            alert.level.label.toUpperCase(),
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.2,
              color: color,
            ),
          ),
          const SizedBox(height: 6),
          Text(alert.title, textAlign: TextAlign.center),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            alert.description,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: muted,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 14),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: AppTheme.raised(context),
              borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
            ),
            child: Column(
              children: [
                Text(
                  alert.reading,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleSmall,
                ),
                const SizedBox(height: 3),
                Text(
                  '${alert.lab} · ${alert.timestamp}',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(color: muted),
                ),
              ],
            ),
          ),
        ],
      ),
      actionsAlignment: MainAxisAlignment.center,
      actions: [
        Column(
          children: [
            // Verifying comes first: the point of the camera is to tell a real
            // event from a false alarm before anybody acts.
            FilledButton.icon(
              onPressed: onViewCamera,
              style: FilledButton.styleFrom(backgroundColor: color),
              icon: const Icon(Icons.videocam_outlined, size: 19),
              label: const Text('Check camera'),
            ),
            const SizedBox(height: 8),
            if (onAcknowledge != null)
              OutlinedButton(
                onPressed: onAcknowledge,
                child: const Text('Acknowledge'),
              ),
            if (onAcknowledge != null) const SizedBox(height: 8),
            TextButton(onPressed: onDismiss, child: const Text('Not now')),
          ],
        ),
      ],
    );
  }
}
