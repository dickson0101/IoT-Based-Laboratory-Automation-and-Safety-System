import 'package:flutter/material.dart';

import '../models/lab_models.dart';
import '../state/lab_state.dart';
import '../theme/app_theme.dart';
import '../widgets/camera_view.dart';
import '../widgets/sensor_status_card.dart';
import '../widgets/ui_kit.dart';

/// One camera, full width, with everything known about it.
///
/// Reached by tapping a thumbnail. The grid says a camera exists and is
/// healthy; this page is where somebody actually looks at it, so the view gets
/// the whole screen and the diagnostics sit underneath.
class CameraDetailScreen extends StatelessWidget {
  const CameraDetailScreen({super.key, required this.feed, this.checkingAlert});

  final CameraFeed feed;

  /// The alert this view was opened to verify, when there is one.
  final AlertItem? checkingAlert;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = AppTheme.muted(context);
    final state = LabScope.of(context);

    return Scaffold(
      appBar: AppBar(title: Text(feed.name)),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
          children: [
            Stack(
              children: [
                CameraSurface(feed: feed, aspectRatio: 16 / 9),
                // Expand rather than filling the page by default, so the
                // diagnostics below stay reachable without scrolling.
                Positioned(
                  right: 8,
                  bottom: 8,
                  child: Material(
                    color: Colors.black.withValues(alpha: 0.55),
                    shape: const CircleBorder(),
                    clipBehavior: Clip.antiAlias,
                    child: IconButton(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          fullscreenDialog: true,
                          builder: (_) => _FullscreenCamera(feed: feed),
                        ),
                      ),
                      tooltip: 'Fullscreen',
                      iconSize: 19,
                      color: Colors.white,
                      icon: const Icon(Icons.fullscreen),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),

            if (checkingAlert != null) ...[
              _CheckingStrip(
                alert: checkingAlert!,
                onAcknowledge: state.canAcknowledge
                    ? () {
                        state.acknowledgeAlert(checkingAlert!);
                        showAppSnackBar(
                          context,
                          'Alert acknowledged by ${state.currentUser.name}.',
                        );
                        Navigator.of(context).maybePop();
                      }
                    : null,
              ),
              const SizedBox(height: 18),
            ],

            SectionCard(
              title: 'Feed',
              children: ruledList(context, [
                DataRow2(
                  label: 'Status',
                  value: feed.state.label,
                  emphasis: true,
                  trailing: StatusPill(level: feed.state.level),
                ),
                DataRow2(label: 'Covers', value: feed.zone),
                DataRow2(label: 'Last frame', value: feed.lastFrame),
                DataRow2(label: 'Resolution', value: feed.resolution),
                DataRow2(
                  label: 'Frame rate',
                  value: feed.isLive ? '${feed.framesPerSecond} fps' : '--',
                ),
              ]),
            ),
            const SizedBox(height: 18),

            SectionCard(
              title: 'Board',
              children: ruledList(context, [
                DataRow2(label: 'Controller', value: state.lab.controller),
                DataRow2(label: 'Laboratory', value: state.lab.name),
                DataRow2(label: 'Location', value: state.lab.building),
              ]),
            ),
            const SizedBox(height: 18),

            Container(
              decoration: BoxDecoration(
                color: AppTheme.raised(context),
                borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
              ),
              padding: const EdgeInsets.fromLTRB(13, 12, 13, 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.info_outline, size: 17, color: muted),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Text(
                      feed.isLive
                          ? 'The board reports this camera is healthy. Video '
                                'streaming is not part of the demo build, so '
                                'no picture is shown.'
                          : 'This camera stopped reporting ${feed.lastFrame}. '
                                'Until it returns, this zone cannot be '
                                'checked visually.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: muted,
                        height: 1.45,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The alert being verified, with the action that clears it.
class _CheckingStrip extends StatelessWidget {
  const _CheckingStrip({required this.alert, required this.onAcknowledge});

  final AlertItem alert;
  final VoidCallback? onAcknowledge;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = alert.level.color(context);
    final done = alert.acknowledged || alert.resolved;

    return Container(
      decoration: BoxDecoration(
        color: alert.level.surface(context),
        borderRadius: BorderRadius.circular(AppTheme.radius),
        border: Border(left: BorderSide(color: color, width: 3)),
      ),
      padding: const EdgeInsets.fromLTRB(13, 12, 13, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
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
                      alert.reading,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: AppTheme.muted(context),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (!done && onAcknowledge != null) ...[
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton(
                onPressed: onAcknowledge,
                style: FilledButton.styleFrom(
                  backgroundColor: color,
                  minimumSize: const Size(0, 42),
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                ),
                child: const Text('Confirmed — acknowledge'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// The camera filling the screen, in landscape.
class _FullscreenCamera extends StatelessWidget {
  const _FullscreenCamera({required this.feed});

  final CameraFeed feed;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(feed.name),
        leading: IconButton(
          onPressed: () => Navigator.of(context).maybePop(),
          tooltip: 'Close',
          icon: const Icon(Icons.close),
        ),
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: CameraSurface(feed: feed, aspectRatio: 4 / 3),
        ),
      ),
    );
  }
}
