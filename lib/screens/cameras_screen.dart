import 'package:flutter/material.dart';

import '../models/lab_models.dart';
import '../state/lab_state.dart';
import '../theme/app_theme.dart';
import '../widgets/camera_view.dart';
import '../widgets/ui_kit.dart';
import 'camera_detail_screen.dart';

/// Camera views for the laboratory.
///
/// The cameras exist to answer one question: is what the sensors reported
/// actually happening? Each camera is a large card — the picture, its name and
/// state, and the area it covers — and tapping one opens it full size.
class CamerasScreen extends StatelessWidget {
  const CamerasScreen({super.key, this.checkingAlert});

  /// The alert the administrator came here to verify, when they arrived from
  /// one. Null when the page was opened from the tab bar.
  final AlertItem? checkingAlert;

  void _open(BuildContext context, CameraFeed feed, AlertItem? subject) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CameraDetailScreen(feed: feed, checkingAlert: subject),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = LabScope.of(context);
    final cameras = state.cameras;
    final liveCount = cameras.where((c) => c.isLive).length;

    // Arriving from an alert, verify against that one; otherwise fall back to
    // whatever is still waiting on somebody.
    final pending = state.alerts
        .where((a) => !a.acknowledged && !a.resolved)
        .toList();
    final subject = checkingAlert ?? (pending.isEmpty ? null : pending.first);

    return Scaffold(
      appBar: checkingAlert == null
          ? null
          : AppBar(title: const Text('Verify alert')),
      body: SafeArea(
        bottom: false,
        top: checkingAlert != null,
        child: Column(
          children: [
            if (checkingAlert == null)
              PageHeading(
                title: 'Cameras',
                subtitle: '$liveCount of ${cameras.length} live',
              ),
            Expanded(
              child: ListView(
                padding: EdgeInsets.fromLTRB(
                  16,
                  checkingAlert == null ? 0 : 14,
                  16,
                  24,
                ),
                children: [
                  if (subject != null) ...[
                    _VerifyStrip(alert: subject),
                    const SizedBox(height: 16),
                  ],

                  // One full-width card per camera: with a single camera a
                  // grid of small thumbnails left most of the page empty.
                  for (final feed in cameras) ...[
                    _CameraCard(
                      feed: feed,
                      onTap: () => _open(context, feed, subject),
                    ),
                    const SizedBox(height: 14),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Names the alert being checked, so the page states its own purpose.
class _VerifyStrip extends StatelessWidget {
  const _VerifyStrip({required this.alert});

  final AlertItem alert;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = alert.level.color(context);

    return Container(
      decoration: BoxDecoration(
        color: alert.level.surface(context),
        borderRadius: BorderRadius.circular(AppTheme.radius),
        border: Border(left: BorderSide(color: color, width: 3)),
      ),
      padding: const EdgeInsets.fromLTRB(13, 12, 13, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(alert.icon, size: 18, color: color),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Checking: ${alert.title}',
                  style: theme.textTheme.titleSmall,
                ),
                const SizedBox(height: 3),
                Text(
                  '${alert.reading.replaceAll(RegExp(r'\s*\(.*\)\s*$'), '')}'
                  ' · ${alert.timestamp}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: AppTheme.muted(context),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A camera as a large card: picture first, then name, state and coverage.
class _CameraCard extends StatelessWidget {
  const _CameraCard({required this.feed, required this.onTap});

  final CameraFeed feed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = AppTheme.muted(context);
    final level = feed.state.level;

    return Card(
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CameraSurface(feed: feed, aspectRatio: 16 / 10),
              const SizedBox(height: 14),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(feed.name, style: theme.textTheme.titleMedium),
                          const SizedBox(height: 2),
                          Text(
                            feed.zone,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: level.surface(context),
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            feed.isLive
                                ? Icons.check_circle
                                : Icons.error_outline,
                            size: 18,
                            color: level.color(context),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            feed.isLive ? 'Working' : feed.state.label,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: level.color(context),
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: onTap,
                  icon: const Icon(Icons.open_in_full, size: 20),
                  label: const Text('Open camera'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
