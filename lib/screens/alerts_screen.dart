import 'package:flutter/material.dart';

import '../logic/lab_time.dart';
import '../models/lab_records.dart';
import '../state/lab_state.dart';
import '../theme/app_theme.dart';
import 'alert_report_screen.dart';
import 'camera_screen.dart';
import 'health_screen.dart';

/// Everything that is wrong right now, then what happened before.
///
/// "Now" comes from the board's live state, so it is never out of date:
/// an alarm, a sensor that stopped answering, the board going offline, a
/// repair waiting. "Earlier" is the alarm record.
class AlertsScreen extends StatelessWidget {
  const AlertsScreen({super.key, this.onOpenHome});

  /// Takes the person to Home, where an alarm is handled.
  final VoidCallback? onOpenHome;

  @override
  Widget build(BuildContext context) {
    final lab = LabScope.of(context);
    final now = _alertsNow(context, lab, onOpenHome: onOpenHome);
    final earlier = lab.alerts.take(earlierShown).toList();

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(4, 12, 4, 0),
              child: Text(
                'Alerts',
                style: TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.4,
                ),
              ),
            ),
            _Heading(
              now.isEmpty
                  ? 'Now'
                  : now.length == 1
                  ? 'Now · 1 thing'
                  : 'Now · ${now.length} things',
            ),
            if (now.isEmpty)
              const _AllClear()
            else
              _Group(children: [for (final item in now) _NowRow(item: item)]),
            const _Heading('Earlier'),
            if (earlier.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text(
                  'No alarms on record.',
                  style: TextStyle(
                    color: AppTheme.muted(context),
                    fontSize: 16,
                  ),
                ),
              )
            else
              _Group(
                children: [
                  for (final alert in earlier) _EarlierRow(alert: alert),
                  if (lab.alerts.length > earlierShown)
                    ShowAllRow(count: lab.alerts.length),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

/// How many past alerts a list shows before "Show all".
const int earlierShown = 5;

/// The last row of a shortened alert list; opens every alert on record.
class ShowAllRow extends StatelessWidget {
  const ShowAllRow({super.key, required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return InkWell(
      onTap: () => Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => const AllAlertsScreen())),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 52),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Show all $count',
                  style: TextStyle(
                    color: primary,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Icon(Icons.chevron_right, color: primary),
            ],
          ),
        ),
      ),
    );
  }
}

/// Every alert on record, newest first.
class AllAlertsScreen extends StatelessWidget {
  const AllAlertsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final alerts = LabScope.of(context).alerts;
    return Scaffold(
      appBar: AppBar(title: Text('All alerts · ${alerts.length}')),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
          children: [
            if (alerts.isEmpty)
              Text(
                'No alarms on record.',
                style: TextStyle(color: AppTheme.muted(context), fontSize: 16),
              )
            else
              _Group(
                children: [
                  for (final alert in alerts) _EarlierRow(alert: alert),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

/// How many things are wrong right now, for the badge on the tab.
int alertsNowCount(LabState lab) {
  final open = lab.openHealth.length;
  return (lab.safety?.isAlarm ?? false ? 1 : 0) +
      lab.attention.where((a) => a.kind != AttentionKind.health).length +
      open;
}

enum _Tone { danger, warning, info }

class _Now {
  const _Now({
    required this.icon,
    required this.tone,
    required this.title,
    this.detail,
    this.onTap,
  });

  final IconData icon;
  final _Tone tone;
  final String title;
  final String? detail;
  final VoidCallback? onTap;
}

List<_Now> _alertsNow(
  BuildContext context,
  LabState lab, {
  VoidCallback? onOpenHome,
}) {
  void open(Widget page) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

  final safety = lab.safety;
  return [
    if (safety != null && safety.isAlarm)
      _Now(
        icon: safety.heat && !safety.smoke
            ? Icons.thermostat
            : Icons.local_fire_department,
        tone: _Tone.danger,
        title: safety.heat && !safety.smoke ? 'Room too hot' : 'Gas detected',
        detail: 'Open Home to handle it.',
        onTap: onOpenHome,
      ),
    for (final item in lab.attention)
      if (item.kind != AttentionKind.health)
        _Now(
          icon: switch (item.kind) {
            AttentionKind.offline => Icons.cloud_off,
            AttentionKind.noData => Icons.sync_problem,
            AttentionKind.unknown => Icons.help_outline,
            AttentionKind.suspected => Icons.air,
            AttentionKind.paused => Icons.pause_circle_outline,
            AttentionKind.fault => Icons.sensors_off,
            AttentionKind.warmingUp => Icons.hourglass_top,
            AttentionKind.health => Icons.build_outlined,
            AttentionKind.loadFailed => Icons.sync_problem,
          },
          tone: switch (item.kind) {
            AttentionKind.suspected || AttentionKind.fault => _Tone.danger,
            AttentionKind.warmingUp => _Tone.info,
            _ => _Tone.warning,
          },
          title: item.title,
          detail: item.detail,
          onTap:
              item.kind == AttentionKind.suspected ||
                  item.kind == AttentionKind.paused
              ? () => open(const CameraScreen())
              : null,
        ),
    for (final repair in lab.openHealth)
      _Now(
        icon: Icons.build_outlined,
        tone: _Tone.warning,
        title: repair.fromBoard
            ? '${repair.location} needs a look'
            : 'Reported: ${repair.location}',
        detail: repair.note,
        onTap: () => open(const HealthScreen()),
      ),
  ];
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 18, 4, 10),
      child: Text(
        text,
        style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
      ),
    );
  }
}

/// White panel, rows split by hairlines.
class _Group extends StatelessWidget {
  const _Group({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final line = AppTheme.line(context);
    return Material(
      color: Theme.of(context).colorScheme.surface,
      borderRadius: BorderRadius.circular(AppTheme.radius),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) Divider(height: 1, indent: 64, color: line),
            children[i],
          ],
        ],
      ),
    );
  }
}

class _AllClear extends StatelessWidget {
  const _AllClear();

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final fill = dark ? const Color(0xFF173A28) : const Color(0xFFE4F5EA);
    final ink = dark ? const Color(0xFF8FE0AE) : const Color(0xFF0F5C31);
    return Material(
      color: fill,
      borderRadius: BorderRadius.circular(AppTheme.radius),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Row(
          children: [
            Icon(Icons.check_circle, color: ink, size: 32),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Nothing needs attention',
                    style: TextStyle(
                      color: ink,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'The board is online, the air is clean and every sensor '
                    'answers.',
                    style: TextStyle(color: ink, fontSize: 15, height: 1.35),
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

class _NowRow extends StatelessWidget {
  const _NowRow({required this.item});

  final _Now item;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final (Color fill, Color ink) = switch (item.tone) {
      _Tone.danger =>
        dark
            ? (const Color(0xFF4A1C1A), const Color(0xFFFF9E94))
            : (const Color(0xFFFDE4E1), AppTheme.dangerRed),
      _Tone.warning =>
        dark
            ? (const Color(0xFF3A2E10), const Color(0xFFFFD27A))
            : (const Color(0xFFFFF4D6), const Color(0xFF6B4A00)),
      _Tone.info => (AppTheme.raised(context), AppTheme.muted(context)),
    };

    return InkWell(
      onTap: item.onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 14, 10, 14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(color: fill, shape: BoxShape.circle),
              child: Icon(item.icon, color: ink, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.title,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (item.detail case final detail?) ...[
                    const SizedBox(height: 2),
                    Text(
                      detail,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppTheme.muted(context),
                        fontSize: 15,
                        height: 1.35,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (item.onTap != null)
              Icon(Icons.chevron_right, color: AppTheme.muted(context)),
          ],
        ),
      ),
    );
  }
}

class _EarlierRow extends StatelessWidget {
  const _EarlierRow({required this.alert});

  final AlertItem alert;

  @override
  Widget build(BuildContext context) {
    final lab = LabScope.of(context);
    final muted = AppTheme.muted(context);
    final icon = switch (alert.category) {
      _ when alert.isOffline => Icons.cloud_off,
      AlertCategory.safety => Icons.local_fire_department_outlined,
      AlertCategory.temperature => Icons.thermostat,
      AlertCategory.connectivity => Icons.sensors_off_outlined,
    };
    final parts = [
      alert.stageLabel,
      LabTime.stamp(alert.occurredAt, lab.now),
      // What the technician decided, so the list says more than "closed".
      ?switch (alert.outcome) {
        CheckOutcome.real => 'Real',
        CheckOutcome.falseAlarm => 'No problem found',
        CheckOutcome.test => 'Test',
        null => null,
      },
      if (alert.demo) 'Demo',
    ];

    return InkWell(
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => AlertReportScreen(alertId: alert.id),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 14, 10, 14),
        child: Row(
          children: [
            SizedBox(width: 38, child: Icon(icon, color: muted, size: 24)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    alert.title,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    parts.join(' · '),
                    style: TextStyle(color: muted, fontSize: 15),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right, color: muted),
          ],
        ),
      ),
    );
  }
}
