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
import '../widgets/system_status_card.dart';
import '../widgets/ui_kit.dart';
import 'diagnostics_screen.dart';
import 'history_screen.dart';

/// Room overview, ordered by what needs a person.
///
/// Anything unacknowledged leads the page and can be cleared without leaving
/// it; when nothing is wrong that slot shrinks to a single line. Everything
/// below is reference material: the class that explains why the room is in
/// use, the live readings, today's trend, the equipment, and the recent log.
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

  String get _greeting {
    final hour = _now.hour;
    if (hour < 12) return 'Good morning';
    if (hour < 18) return 'Good afternoon';
    return 'Good evening';
  }

  @override
  Widget build(BuildContext context) {
    final state = LabScope.of(context);
    final lab = state.lab;

    // Only alerts that still want a person appear at the top. Two is enough to
    // convey urgency; the rest stay one tap away on the Alerts tab.
    final pending = state.alerts
        .where((a) => !a.acknowledged && !a.resolved)
        .toList();
    final leading = pending.take(2).toList();

    final cameras = MockData.cameras;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            PageHeading(
              title: 'Lab Monitoring System',
              actions: [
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
                  // --- Who and where, demoted out of the bar ---------------
                  _GreetingLine(
                    greeting: _greeting,
                    name: state.currentUser.name.split(' ').first,
                    lab: '${lab.name} · ${lab.building}',
                  ),
                  const SizedBox(height: 16),

                  // --- The readings, which is what the room is for ---------
                  const _RoomHero(),
                  const SizedBox(height: 12),

                  // --- Proof the hardware is actually running --------------
                  SystemStatusCard(
                    controller: lab.controller,
                    lastSync: '${(_now.second % 9) + 1}s ago',
                    uptime: '4d 6h',
                    sensorsOnline: MockData.sensorTypes.length,
                    sensorsTotal: MockData.sensorTypes.length,
                    camerasOnline: cameras.where((c) => c.isLive).length,
                    camerasTotal: cameras.length,
                    // Tapping the hardware card asks whether anything is
                    // wrong with it, which is what Diagnostics answers.
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const DiagnosticsScreen(),
                      ),
                    ),
                  ),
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

                  // --- Needs attention ------------------------------------
                  // Moved below the readings: a critical alert interrupts with
                  // a dialog the moment it fires, so this list is the record
                  // rather than the warning.
                  if (leading.isEmpty)
                    AllClearRow(
                      checkedAt: _formattedTime,
                      onTap: widget.onOpenAlerts,
                    )
                  else ...[
                    SectionHeader(
                      title: 'Needs attention',
                      action: TextButton(
                        onPressed: widget.onOpenAlerts,
                        child: Text(
                          pending.length > leading.length
                              ? 'All ${pending.length}'
                              : 'View all',
                        ),
                      ),
                    ),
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
                  child: Text('TEMPERATURE', style: AppTheme.label(context)),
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
                        fontSize: 10.5,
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
    final muted = AppTheme.muted(context);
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
                      'ENVIRONMENT SCORE',
                      style: AppTheme.label(context),
                    ),
                  ),
                  Icon(Icons.info_outline, size: 16, color: muted),
                  const SizedBox(width: 6),
                  Text(
                    'How it works',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.primary,
                      fontWeight: FontWeight.w600,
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
              const SizedBox(height: 14),

              // The working, on the card. Starts at 100 and lists what each
              // reading cost, so the number is never a bare verdict.
              Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
                decoration: BoxDecoration(
                  color: AppTheme.raised(context),
                  borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Starts at 100',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: muted,
                            ),
                          ),
                        ),
                        Text(
                          '100',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: muted,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                    if (problems.isEmpty) ...[
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Icon(
                            Icons.check_circle_outline,
                            size: 15,
                            color: StatusLevel.normal.color(context),
                          ),
                          const SizedBox(width: 9),
                          Expanded(
                            child: Text(
                              'Nothing deducted — every reading is in its '
                              'comfortable band',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: muted,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ] else
                      for (final factor in problems) ...[
                        const SizedBox(height: 8),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: RichText(
                                text: TextSpan(
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: muted,
                                  ),
                                  children: [
                                    TextSpan(
                                      text: '${factor.label} ',
                                      style: TextStyle(
                                        color: theme.colorScheme.onSurface,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    TextSpan(text: factor.note.toLowerCase()),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Text(
                              factor.penalty >= 100
                                  ? 'cap 10'
                                  : '-${factor.penalty}',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: StatusLevel.warning.color(context),
                                fontWeight: FontWeight.w700,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ],
                    const SizedBox(height: 9),
                    Divider(height: 1, color: AppTheme.line(context)),
                    const SizedBox(height: 9),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Score now',
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        Text(
                          '${score.value}',
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: colour,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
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
            text: 'Automatic control is on. Devices follow the timetable.',
            actionLabel: 'Control',
            onAction: onOpenControl,
          )
        else if (!state.canControl)
          const _HintRow(
            icon: Icons.lock_outline,
            text: 'Your account can view devices but not operate them.',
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
    final cameras = MockData.cameras;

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
              childAspectRatio: 0.92,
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

/// The greeting and which room is being watched.
///
/// Demoted out of the app bar: the bar names the product, and who is signed in
/// is not what somebody opens a monitoring app to find out.
class _GreetingLine extends StatelessWidget {
  const _GreetingLine({
    required this.greeting,
    required this.name,
    required this.lab,
  });

  final String greeting;
  final String name;
  final String lab;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = AppTheme.muted(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('$greeting, $name', style: theme.textTheme.titleMedium),
        const SizedBox(height: 2),
        Text(
          lab,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodySmall?.copyWith(color: muted),
        ),
      ],
    );
  }
}
