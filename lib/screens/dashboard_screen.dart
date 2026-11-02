import 'dart:async';

import 'package:flutter/material.dart';

import '../data/mock_data.dart';
import '../logic/decision_engine.dart';
import '../models/lab_models.dart';
import '../state/lab_state.dart';
import '../theme/app_theme.dart';
import '../widgets/attention_banner.dart';
import '../widgets/camera_view.dart';
import '../widgets/device_tile.dart';
import '../widgets/reading_sheet.dart';
import '../widgets/ring_gauge.dart';
import '../widgets/score_sheet.dart';
import '../widgets/sensor_status_card.dart';
import '../widgets/ui_kit.dart';
import 'history_screen.dart';

/// Room overview, ordered by what needs a person.
///
/// The page opens with one plain answer — is the lab safe? — in words, an icon
/// and a colour. Anything unacknowledged follows straight under it and can be
/// cleared without leaving the page. Everything below is reference material:
/// the comfort score, the live readings, the equipment, and today's trend.
/// Hardware health lives in Profile > Diagnostics, away from the main view.
class DashboardScreen extends StatefulWidget {
  const DashboardScreen({
    super.key,
    required this.onOpenControl,
    required this.onOpenAlerts,
    required this.onOpenCameras,
    required this.onOpenTimetable,
  });

  final VoidCallback onOpenControl;
  final VoidCallback onOpenAlerts;
  final VoidCallback onOpenCameras;
  final VoidCallback onOpenTimetable;

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  /// Which group the chips below the schedule are showing.
  int _detailTab = 0;

  late DateTime _now;
  Timer? _clock;

  @override
  void initState() {
    super.initState();
    _now = DateTime.now();
    _clock = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
  }

  @override
  void dispose() {
    _clock?.cancel();
    super.dispose();
  }

  String get _formattedTime {
    final hour12 = _now.hour % 12 == 0 ? 12 : _now.hour % 12;
    final minute = _now.minute.toString().padLeft(2, '0');
    return '$hour12:$minute ${_now.hour < 12 ? 'am' : 'pm'}';
  }

  @override
  Widget build(BuildContext context) {
    final state = LabScope.of(context);
    final lab = state.lab;
    // Read from the theme so this rebuilds the moment the theme changes.
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // Only alerts that still want a person appear at the top. Two is enough to
    // convey urgency; the rest stay one tap away on the Alerts tab.
    final pending = state.alerts
        .where((a) => !a.acknowledged && !a.resolved)
        .toList();
    final leading = pending.take(2).toList();

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            // The greeting is the heading and the room is its subtitle, so
            // the page spends two lines, not four, before the safety verdict.
            PageHeading(
              title: 'Hello, ${state.currentUser.name.split(' ').first}',
              subtitle: lab.name,
              actions: [
                // Sun in dark mode, moon in light mode: the icon shows what a
                // tap will switch to.
                IconButton(
                  onPressed: state.toggleThemeMode,
                  tooltip: isDark
                      ? 'Switch to light mode'
                      : 'Switch to dark mode',
                  icon: Icon(
                    isDark
                        ? Icons.light_mode_outlined
                        : Icons.dark_mode_outlined,
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const HistoryScreen(),
                    ),
                  ),
                  tooltip: 'History and logs',
                  icon: const Icon(Icons.insights_outlined),
                ),
                IconButton(
                  onPressed: widget.onOpenAlerts,
                  tooltip: 'Alerts',
                  icon: state.activeAlertCount == 0
                      ? const Icon(Icons.notifications_outlined)
                      : Badge(
                          backgroundColor: StatusLevel.critical.color(context),
                          label: Text('${state.activeAlertCount}'),
                          child: const Icon(Icons.notifications_outlined),
                        ),
                ),
              ],
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                children: [
                  // --- The one question: is the lab safe right now? --------
                  // Answered first, in words, with an icon and a colour, so
                  // nobody has to read the readings to find out.
                  _SafetyStatus(
                    pending: pending,
                    smokeDetected: state.smokeDetected,
                    checkedAt: _formattedTime,
                    onOpenAlerts: widget.onOpenAlerts,
                  ),

                  // --- What needs a person, straight under the verdict -----
                  if (leading.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    for (var i = 0; i < leading.length; i++) ...[
                      if (i != 0) const SizedBox(height: 10),
                      AttentionBanner(
                        alert: leading[i],
                        onAcknowledge: state.canAcknowledge
                            ? () {
                                state.acknowledgeAlert(leading[i]);
                                showAppSnackBar(
                                  context,
                                  'Alert acknowledged by '
                                  '${state.currentUser.name}.',
                                );
                              }
                            : null,
                        onDetails: widget.onOpenCameras,
                        detailsLabel: 'Check camera',
                      ),
                    ],
                  ],
                  const SizedBox(height: 20),

                  // --- The room's comfort, as one score --------------------
                  const _RoomHero(),
                  const SizedBox(height: 20),

                  // --- Detail switcher -------------------------------------
                  FilterChips(
                    labels: const [
                      'Environment',
                      'Devices',
                      'Cameras',
                      'Activity',
                    ],
                    selectedIndex: _detailTab,
                    onSelected: (i) => setState(() => _detailTab = i),
                  ),
                  const SizedBox(height: 14),
                  switch (_detailTab) {
                    0 => const _EnvironmentGrid(),
                    1 => _DeviceGrid(onOpenControl: widget.onOpenControl),
                    2 => _CameraRow(onOpenCameras: widget.onOpenCameras),
                    _ => const _ActivityLog(),
                  },
                  const SizedBox(height: 20),

                  // --- Today's trend ---------------------------------------
                  SectionHeader(
                    title: 'Today',
                    action: TextButton(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const HistoryScreen(),
                        ),
                      ),
                      child: const Text('History'),
                    ),
                  ),
                  const _TrendCard(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The live environment readings, each with a short history derived from the
/// day's trend so the tile shows a direction rather than a bare number.
class _EnvironmentGrid extends StatelessWidget {
  const _EnvironmentGrid();

  /// Normalises the trend series a reading belongs to. Readings the recorded
  /// trend does not cover get no sparkline rather than an invented one.
  List<double>? _historyFor(String label) {
    final trend = MockData.trend;

    switch (label) {
      case 'Temperature':
        final values = trend.map((p) => p.temperature).toList();
        final min = values.reduce((a, b) => a < b ? a : b);
        final max = values.reduce((a, b) => a > b ? a : b);
        final span = max - min;
        return [for (final v in values) span == 0 ? 0.5 : (v - min) / span];
      case 'Occupancy':
        final values = trend.map((p) => p.occupancy.toDouble()).toList();
        final max = values.reduce((a, b) => a > b ? a : b);
        return [for (final v in values) max == 0 ? 0.0 : v / max];
      default:
        return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = LabScope.of(context);

    final readings = state.liveReadings;

    Widget tileFor(SensorReading reading) => SensorStatusCard(
      reading: reading,
      history: _historyFor(reading.label),
      onTap: () => ReadingSheet.show(
        context,
        reading: reading,
        // Only temperature is judged against a threshold.
        warningAt: reading.label == 'Temperature'
            ? state.warningTemperature
            : null,
        criticalAt: reading.label == 'Temperature'
            ? state.criticalTemperature
            : null,
      ),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth > 520 ? 4 : 2;

        // Laid out row by row rather than as a GridView so an odd reading at
        // the end spans the full width instead of sitting beside a hole, and
        // IntrinsicHeight so each row is as tall as its content rather than a
        // fixed ratio that leaves gaps under the shorter cards.
        final rows = <Widget>[];
        for (var i = 0; i < readings.length; i += columns) {
          final row = readings.skip(i).take(columns).toList();

          if (rows.isNotEmpty) rows.add(const SizedBox(height: 10));

          rows.add(
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var j = 0; j < row.length; j++) ...[
                    if (j != 0) const SizedBox(width: 10),
                    Expanded(child: tileFor(row[j])),
                  ],
                ],
              ),
            ),
          );
        }

        return Column(children: rows);
      },
    );
  }
}

/// What the system did today, most recent first.
class _ActivityLog extends StatelessWidget {
  const _ActivityLog();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = AppTheme.muted(context);
    final entries = MockData.systemLog.reversed.toList();

    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Column(
          children: ruledList(context, [
            for (final entry in entries)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 42,
                      child: Text(
                        entry.time,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: muted,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        entry.message,
                        style: theme.textTheme.bodyMedium,
                      ),
                    ),
                  ],
                ),
              ),
          ]),
        ),
      ),
    );
  }
}

/// The day's temperature, with the peak and the current hour called out.
class _TrendCard extends StatelessWidget {
  const _TrendCard();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = AppTheme.muted(context);
    final trend = MockData.trend;

    final temps = trend.map((p) => p.temperature).toList();
    final min = temps.reduce((a, b) => a < b ? a : b);
    final max = temps.reduce((a, b) => a > b ? a : b);
    final span = max - min;
    final peakIndex = temps.indexOf(max);
    final currentIndex = trend.length - 1;

    // Scaled from just above zero so the smallest bar still has body.
    final values = [
      for (final t in temps) span == 0 ? 0.5 : 0.12 + 0.88 * (t - min) / span,
    ];

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Temperature today',
                    style: AppTheme.label(context),
                  ),
                ),
                Text(
                  '${trend.length} hours',
                  style: theme.textTheme.bodySmall?.copyWith(color: muted),
                ),
              ],
            ),
            const SizedBox(height: 14),
            BarSpark(
              values: values,
              height: 68,
              currentIndex: currentIndex,
              highlightIndexes: {peakIndex},
              gap: 5,
              radius: 3,
            ),
            const SizedBox(height: 7),
            Row(
              children: [
                for (final point in trend)
                  Expanded(
                    child: Text(
                      point.label.split(':').first,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: muted,
                        fontSize: 13,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Divider(height: 1, color: AppTheme.line(context)),
            const SizedBox(height: 11),
            Row(
              children: [
                LegendDot(
                  color: theme.colorScheme.primary,
                  label: 'Now ${temps.last.toStringAsFixed(1)} °C',
                ),
                const SizedBox(width: 16),
                LegendDot(
                  color: StatusLevel.warning.color(context),
                  label: 'Peak ${max.toStringAsFixed(1)} °C',
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The headline: one figure for the whole room, with its working on the card.
///
/// A single temperature was the biggest number on the page but only ever
/// answered one question. This scores every reading together, and shows what
/// is costing points right there — a score whose reasoning is hidden behind an
/// icon is a verdict, not an explanation.
class _RoomHero extends StatelessWidget {
  const _RoomHero();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final state = LabScope.of(context);

    final score = state.environmentScore;
    final problems = score.problems;
    final colour = score.level.color(context);

    return Card(
      child: InkWell(
        onTap: () => ScoreSheet.show(context, score),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Room comfort score',
                      style: AppTheme.label(context),
                    ),
                  ),
                  Icon(
                    Icons.info_outline,
                    size: 20,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    'Details',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              RingGauge(
                value: score.value.toDouble(),
                min: 0,
                max: 100,
                label: '${score.value}',
                unit: '',
                caption: score.label,
                color: colour,
              ),
              const SizedBox(height: 12),

              // One plain sentence instead of the full arithmetic; the
              // breakdown is a tap away in the score sheet.
              Row(
                children: [
                  Icon(
                    problems.isEmpty ? Icons.check_circle : Icons.error_outline,
                    size: 24,
                    color: problems.isEmpty
                        ? StatusLevel.normal.color(context)
                        : StatusLevel.warning.color(context),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      problems.isEmpty
                          ? 'All readings are normal'
                          : 'Check: ${problems.map((f) => f.label).join(', ')}',
                      style: theme.textTheme.bodyLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              const _OccupancyRow(),
            ],
          ),
        ),
      ),
    );
  }
}

/// What the room's occupancy sensor can honestly report.
///
/// The PIR knows whether anybody is there, never how many, so the card states
/// presence and how long it has held rather than a count the hardware cannot
/// produce.
class _OccupancyRow extends StatelessWidget {
  const _OccupancyRow();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = AppTheme.muted(context);
    final state = LabScope.of(context);
    final occupied = state.occupancy.isOccupied;

    final duration = occupied
        ? '${state.minutesOccupied} min'
        : '${state.minutesEmpty} min';

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
      decoration: BoxDecoration(
        color: AppTheme.raised(context),
        borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Icon(
                occupied ? Icons.groups_outlined : Icons.meeting_room_outlined,
                size: 18,
                color: occupied ? StatusLevel.normal.color(context) : muted,
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      state.occupancy.label,
                      style: theme.textTheme.titleSmall,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      occupied
                          ? 'For the last $duration'
                          : 'Empty for $duration',
                      style: theme.textTheme.bodySmall?.copyWith(color: muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DeviceGrid extends StatelessWidget {
  const _DeviceGrid({required this.onOpenControl});

  final VoidCallback onOpenControl;

  @override
  Widget build(BuildContext context) {
    final state = LabScope.of(context);

    // Automatic mode owns the devices, so the dashboard switches are live only
    // when somebody has taken manual control.
    final canOperate = state.canControl && !state.automaticMaster;

    return Column(
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final columns = constraints.maxWidth > 520 ? 4 : 2;
            return GridView.count(
              crossAxisCount: columns,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 1.32,
              children: [
                for (final item in state.equipment)
                  DeviceTile(
                    item: item,
                    enabled: canOperate,
                    onToggle: (value) {
                      state.setEquipmentOn(item, value);
                      showAppSnackBar(
                        context,
                        '${item.name} turned ${value ? 'on' : 'off'}.',
                      );
                    },
                    onTap: onOpenControl,
                    stateLine: item.setPoint != null && item.isOn
                        ? '${item.setPoint!.toStringAsFixed(1)} °C · ${item.stateLabel}'
                        : null,
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 12),
        if (state.automaticMaster)
          _HintRow(
            icon: Icons.auto_mode,
            text: 'Automatic control is on.',
            actionLabel: 'Control',
            onAction: onOpenControl,
          )
        else if (!state.canControl)
          const _HintRow(
            icon: Icons.lock_outline,
            text: 'View only: you cannot switch devices.',
            actionLabel: null,
            onAction: null,
          ),
      ],
    );
  }
}

/// A single explanatory line under a section, with an optional action.
class _HintRow extends StatelessWidget {
  const _HintRow({
    required this.icon,
    required this.text,
    required this.actionLabel,
    required this.onAction,
  });

  final IconData icon;
  final String text;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final muted = AppTheme.muted(context);

    return Row(
      children: [
        Icon(icon, size: 15, color: muted),
        const SizedBox(width: 9),
        Expanded(
          child: Text(
            text,
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: muted),
          ),
        ),
        if (actionLabel != null)
          TextButton(onPressed: onAction, child: Text(actionLabel!)),
      ],
    );
  }
}

/// Cameras as small thumbnails; the full view is a tap away.
class _CameraRow extends StatelessWidget {
  const _CameraRow({required this.onOpenCameras});

  final VoidCallback onOpenCameras;

  @override
  Widget build(BuildContext context) {
    final cameras = LabScope.of(context).cameras;

    return Column(
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final columns = constraints.maxWidth > 520 ? 4 : 2;
            return GridView.count(
              crossAxisCount: columns,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 0.84,
              children: [
                for (final feed in cameras)
                  CameraThumb(feed: feed, onTap: onOpenCameras),
              ],
            );
          },
        ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: onOpenCameras,
            child: const Text('Open cameras'),
          ),
        ),
      ],
    );
  }
}

/// The answer to "is the lab safe right now?", as the first thing on the page.
///
/// A solid block of the status colour with white type: one word for the state,
/// one line for what it means, and — only when something is wrong — one button
/// to deal with it. Icon and words carry the meaning, never colour alone.
class _SafetyStatus extends StatelessWidget {
  const _SafetyStatus({
    required this.pending,
    required this.smokeDetected,
    required this.checkedAt,
    required this.onOpenAlerts,
  });

  /// Alerts that are neither acknowledged nor resolved.
  final List<AlertItem> pending;

  /// Acknowledging a smoke alert does not clear the air, so live smoke keeps
  /// the verdict at danger until the alarm is reset.
  final bool smokeDetected;
  final String checkedAt;
  final VoidCallback onOpenAlerts;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    final hasCritical =
        smokeDetected || pending.any((a) => a.level == StatusLevel.critical);
    final level = !hasCritical && pending.isEmpty
        ? StatusLevel.normal
        : hasCritical
        ? StatusLevel.critical
        : StatusLevel.warning;

    // Deep, light-mode shades so white text stays above 4.5:1 in both themes.
    final background = switch (level) {
      StatusLevel.normal => const Color(0xFF15803D),
      StatusLevel.critical => const Color(0xFFB42318),
      _ => const Color(0xFF9A6700),
    };

    final problems = pending.length == 1
        ? '1 problem needs attention'
        : '${pending.length} problems need attention';

    final (IconData icon, String title, String subtitle) = switch (level) {
      StatusLevel.normal => (
        Icons.check_circle,
        'All safe',
        'Checked at $checkedAt',
      ),
      StatusLevel.critical => (
        Icons.warning_rounded,
        'Danger',
        pending.isEmpty ? 'Smoke still detected' : problems,
      ),
      _ => (Icons.info, 'Check needed', problems),
    };

    return Semantics(
      container: true,
      label: 'Lab status: $title. $subtitle',
      child: Container(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.18),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(icon, size: 34, color: Colors.white),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Lab status',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: Colors.white.withValues(alpha: 0.85),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        title,
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontSize: 30,
                          color: Colors.white,
                          height: 1.15,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              subtitle,
              style: theme.textTheme.bodyLarge?.copyWith(color: Colors.white),
            ),
            if (level != StatusLevel.normal) ...[
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: onOpenAlerts,
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: background,
                  ),
                  child: const Text('View alerts'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
