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

  /// The reading without its "(threshold …)" tail: in an emergency the
  /// number matters, the limit it crossed does not.
  String get _shortReading =>
      alert.reading.replaceAll(RegExp(r'\s*\(.*\)\s*$'), '');

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = AppTheme.muted(context);
    final color = alert.level.color(context);

    // Three things only: what happened (icon + title), the reading and when,
    // and what to do. Severity is carried by the colour and the icon.
    return AlertDialog(
      icon: Container(
        width: 72,
        height: 72,
        decoration: BoxDecoration(
          color: alert.level.surface(context),
          shape: BoxShape.circle,
        ),
        child: Icon(alert.icon, size: 40, color: color),
      ),
      title: Text(
        alert.title,
        textAlign: TextAlign.center,
        style: theme.textTheme.headlineSmall?.copyWith(color: color),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            _shortReading,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyLarge?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            alert.timestamp,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(color: muted),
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
              icon: const Icon(Icons.videocam_outlined, size: 22),
              label: const Text('Check camera'),
            ),
            const SizedBox(height: 10),
            if (onAcknowledge != null)
              OutlinedButton(
                onPressed: onAcknowledge,
                child: const Text('Acknowledge'),
              ),
            if (onAcknowledge != null) const SizedBox(height: 6),
            TextButton(onPressed: onDismiss, child: const Text('Not now')),
          ],
        ),
      ],
    );
  }
}
