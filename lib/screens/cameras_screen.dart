import 'package:flutter/material.dart';

import '../data/mock_data.dart';
import '../models/lab_models.dart';
import '../state/lab_state.dart';
import '../theme/app_theme.dart';
import '../widgets/camera_view.dart';
import '../widgets/ui_kit.dart';
import 'camera_detail_screen.dart';

/// Camera views for the laboratory.
///
/// The cameras exist to answer one question: is what the sensors reported
/// actually happening? So the grid is a contact sheet — small, quick to scan,
/// showing which zones can be seen — and tapping one opens it full size.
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
    final theme = Theme.of(context);
    final muted = AppTheme.muted(context);
    final state = LabScope.of(context);
    final lab = state.lab;
    final cameras = MockData.cameras;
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
                subtitle:
                    '$liveCount of ${cameras.length} live · ${lab.controller}',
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

                  LayoutBuilder(
                    builder: (context, constraints) {
                      final columns = constraints.maxWidth > 520 ? 4 : 2;
                      return GridView.count(
                        crossAxisCount: columns,
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        mainAxisSpacing: 12,
                        crossAxisSpacing: 12,
                        childAspectRatio: 0.92,
                        children: [
                          for (final feed in cameras)
                            CameraThumb(
                              feed: feed,
                              onTap: () => _open(context, feed, subject),
                            ),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Tap a camera to open it full size.',
                    style: theme.textTheme.bodySmall?.copyWith(color: muted),
                  ),
                  const SizedBox(height: 20),

                  SectionCard(
                    title: 'Coverage',
                    children: ruledList(context, [
                      for (final feed in cameras)
                        DataRow2(
                          label: feed.name,
                          value: feed.zone,
                          trailing: Container(
                            width: 7,
                            height: 7,
                            decoration: BoxDecoration(
                              color: feed.state.level.color(context),
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                    ]),
                  ),
                  const SizedBox(height: 18),

                  SystemFootnote(
                    text:
                        'Cameras run on the ${lab.controller} board · '
                        'no footage is recorded or stored',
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
                  '${alert.reading} · ${alert.timestamp}',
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
