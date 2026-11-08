import 'dart:async';

import 'package:flutter/material.dart';

import '../logic/decision_engine.dart';
import '../models/lab_models.dart';
import '../state/lab_state.dart';
import '../theme/app_theme.dart';
import '../widgets/attention_banner.dart';
import '../widgets/camera_view.dart';
import '../widgets/reading_sheet.dart';
import '../widgets/reading_gauge.dart';
import '../widgets/ui_kit.dart';
import 'camera_detail_screen.dart';

/// Home: is the lab all right, right now?
///
/// One job only. The safety verdict comes first, anything that needs a person
/// sits straight under it, then the live readings and the latest camera photo.
/// Operating devices, alerts, the timetable and settings each have their own
/// tab, so none of them is repeated here.
class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key, required this.onOpenAlerts});

  final VoidCallback onOpenAlerts;

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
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

  static String _clockLabel(DateTime time) {
    final hour12 = time.hour % 12 == 0 ? 12 : time.hour % 12;
    final minute = time.minute.toString().padLeft(2, '0');
    return '$hour12:$minute ${time.hour < 12 ? 'am' : 'pm'}';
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
    final theme = Theme.of(context);
    final muted = AppTheme.muted(context);
    // Read from the theme so this rebuilds the moment the theme changes.
    final isDark = theme.brightness == Brightness.dark;
    final user = state.currentUser;

    // Only alerts that still want a person appear at the top. Two is enough to
    // convey urgency; the rest stay one tap away on the Alerts tab.
    final pending = state.alerts
        .where((a) => !a.acknowledged && !a.resolved)
        .toList();
    final leading = pending.take(2).toList();

    // Says plainly whether the numbers come from the board or are built in.
    final updatedAt = state.liveUpdatedAt;
    final readingsSource = updatedAt == null
        ? 'Demo values · board not connected'
        : 'From the board · ${_clockLabel(updatedAt.toLocal())}';

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: [
            // --- Who is signed in --------------------------------------------
            Row(
              children: [
                CircleAvatar(
                  radius: 24,
                  backgroundColor: theme.colorScheme.primary,
                  foregroundColor: theme.colorScheme.onPrimary,
                  child: Text(
                    user.initials,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Hi, ${user.name.split(' ').first}',
                        style: theme.textTheme.titleSmall,
                      ),
                      Text(
                        _greeting,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: muted,
                        ),
                      ),
                    ],
                  ),
                ),
                // Sun in dark mode, moon in light mode: the icon shows what a
                // tap will switch to.
                RoundIconButton(
                  onPressed: state.toggleThemeMode,
                  tooltip: isDark
                      ? 'Switch to light mode'
                      : 'Switch to dark mode',
                  icon: isDark
                      ? Icons.light_mode_outlined
                      : Icons.dark_mode_outlined,
                ),
              ],
            ),
            const SizedBox(height: 22),
            Text('Your Lab\nOverview', style: theme.textTheme.headlineMedium),
            const SizedBox(height: 4),
            Text(
              lab.name,
              style: theme.textTheme.bodyMedium?.copyWith(color: muted),
            ),
            const SizedBox(height: 18),

            // --- The room itself, with the safety verdict on it --------------
            _CameraHero(
              verdict: _Verdict.of(pending, smokeDetected: state.smokeDetected),
              checkedAt: _clockLabel(_now),
              onOpen: () => _openCamera(context, null),
            ),

            // --- What needs a person, straight under the verdict -------------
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
                            'Alert acknowledged by ${state.currentUser.name}.',
                          );
                        }
                      : null,
                  onDetails: () => _openCamera(context, leading[i]),
                  detailsLabel: 'Check camera',
                ),
              ],
              const SizedBox(height: 10),
              OutlinedButton(
                onPressed: widget.onOpenAlerts,
                child: const Text('View all alerts'),
              ),
            ],
            const SizedBox(height: 26),

            // --- Live readings -----------------------------------------------
            Text('Live readings', style: theme.textTheme.titleMedium),
            Text(
              readingsSource,
              style: theme.textTheme.bodySmall?.copyWith(color: muted),
            ),
            const SizedBox(height: 12),
            const _ReadingsGrid(),
          ],
        ),
      ),
    );
  }

  void _openCamera(BuildContext context, AlertItem? alert) {
    final state = LabScope.of(context);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            CameraDetailScreen(feed: state.cameras.first, checkingAlert: alert),
      ),
    );
  }
}

/// The live readings as two columns of cards. Tapping one explains it.
class _ReadingsGrid extends StatelessWidget {
  const _ReadingsGrid();

  @override
  Widget build(BuildContext context) {
    final state = LabScope.of(context);
    void explain(String label) {
      final reading = state.liveReadings.firstWhere((r) => r.label == label);
      ReadingSheet.show(
        context,
        reading: reading,
        // Only temperature is judged against a threshold the admin sets.
        warningAt: label == 'Temperature' ? state.warningTemperature : null,
        criticalAt: label == 'Temperature' ? state.criticalTemperature : null,
      );
    }

    final smoke = state.smokeMilliVolts;
    final alarm = LabState.smokeAlarmMilliVolts.toDouble();
    final dark = state.darkBelowLux;

    final tiles = <Widget>[
      ReadingTile(
        icon: Icons.thermostat_outlined,
        label: 'Temperature',
        value: state.temperatureC.toStringAsFixed(1),
        unit: '°C',
        min: 15,
        max: 40,
        position: state.temperatureC,
        zones: [
          GaugeZone(15, state.warningTemperature, StatusLevel.normal),
          GaugeZone(
            state.warningTemperature,
            state.criticalTemperature,
            StatusLevel.warning,
          ),
          GaugeZone(state.criticalTemperature, 40, StatusLevel.critical),
        ],
        trend: state.trendOf((r) => r.temperatureC, deadband: 0.3),
        onTap: () => explain('Temperature'),
      ),
      ReadingTile(
        icon: Icons.water_drop_outlined,
        label: 'Humidity',
        value: state.humidityPercent.toStringAsFixed(0),
        unit: '%',
        min: 0,
        max: 100,
        position: state.humidityPercent,
        // A fixed comfort band; the app has no humidity threshold setting.
        zones: const [
          GaugeZone(0, 30, StatusLevel.warning),
          GaugeZone(30, 70, StatusLevel.normal),
          GaugeZone(70, 100, StatusLevel.warning),
        ],
        trend: state.trendOf((r) => r.humidityPercent, deadband: 2),
        onTap: () => explain('Humidity'),
      ),
      ReadingTile(
        icon: Icons.light_mode_outlined,
        label: 'Light',
        value: '${state.lightLux}',
        unit: ' lux',
        min: 0,
        max: 1000,
        position: state.lightLux.toDouble(),
        zones: [
          GaugeZone(0, dark, StatusLevel.warning),
          GaugeZone(dark, 1000, StatusLevel.normal),
        ],
        trend: state.trendOf((r) => r.lightLux, deadband: 20),
        onTap: () => explain('Light intensity'),
      ),
      ReadingTile(
        icon: Icons.local_fire_department_outlined,
        label: 'Smoke',
        // Before the board reports a voltage, say the state in words.
        value: smoke == null
            ? (state.smokeDetected ? 'Detected' : 'Normal')
            : '$smoke',
        unit: smoke == null ? '' : ' mV',
        min: 0,
        max: 1000,
        position: smoke?.toDouble(),
        // Before a voltage arrives, the word alone carries the state.
        status: smoke == null && state.smokeDetected
            ? StatusLevel.critical
            : null,
        zones: [
          GaugeZone(0, alarm, StatusLevel.normal),
          GaugeZone(alarm, 1000, StatusLevel.critical),
        ],
        trend: state.trendOf((r) => r.smokeMilliVolts.toDouble(), deadband: 30),
        onTap: () => explain('Smoke'),
      ),
      ReadingTile(
        icon: Icons.sensor_occupied_outlined,
        label: 'Occupancy',
        value: state.occupancy.isOccupied ? 'In use' : 'Empty',
        unit: '',
        // A PIR and radar give presence, never a head count.
        caption: switch (state.occupancy) {
          OccupancyState.occupiedActive => 'Movement seen (PIR)',
          OccupancyState.occupiedStill => 'Someone still (radar)',
          OccupancyState.empty => 'Empty for ${state.minutesEmpty} min',
        },
        onTap: () => explain('Occupancy'),
      ),
    ];

    // Row by row so each pair is as tall as its taller card, and the odd
    // last tile spans the full width instead of sitting beside a hole.
    final children = <Widget>[];
    for (var k = 0; k < tiles.length; k += 2) {
      if (k != 0) children.add(const SizedBox(height: 12));
      final pair = tiles.skip(k).take(2).toList();
      children.add(
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var m = 0; m < pair.length; m++) ...[
                if (m != 0) const SizedBox(width: 12),
                Expanded(child: pair[m]),
              ],
            ],
          ),
        ),
      );
    }
    return Column(children: children);
  }
}

/// The overall verdict: is the lab safe right now?
enum _Verdict {
  safe,
  check,
  danger;

  /// Acknowledging a smoke alert does not clear the air, so live smoke keeps
  /// the verdict at danger until the alarm is reset.
  static _Verdict of(List<AlertItem> pending, {required bool smokeDetected}) {
    if (smokeDetected || pending.any((a) => a.level == StatusLevel.critical)) {
      return _Verdict.danger;
    }
    return pending.isEmpty ? _Verdict.safe : _Verdict.check;
  }
}

/// The latest camera photo as the page's main card, with the safety verdict
/// written on it, so the room and its state are seen together.
class _CameraHero extends StatelessWidget {
  const _CameraHero({
    required this.verdict,
    required this.checkedAt,
    required this.onOpen,
  });

  final _Verdict verdict;
  final String checkedAt;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final feed = LabScope.of(context).cameras.first;

    // Deep shades so white text stays above 4.5:1 over the photo.
    final (Color colour, IconData icon, String title) = switch (verdict) {
      _Verdict.safe => (
        const Color(0xFF15803D),
        Icons.verified_user,
        'All safe',
      ),
      _Verdict.check => (const Color(0xFF9A6700), Icons.info, 'Check needed'),
      _Verdict.danger => (
        const Color(0xFFB42318),
        Icons.warning_rounded,
        'Danger',
      ),
    };

    return Semantics(
      container: true,
      label: 'Lab status: $title. Checked at $checkedAt',
      child: GestureDetector(
        onTap: onOpen,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(AppTheme.radius),
          child: Stack(
            children: [
              CameraSurface(feed: feed, aspectRatio: 4 / 3),
              // The verdict, bottom-left, on a solid pill of its colour.
              Positioned(
                left: 12,
                right: 12,
                bottom: 12,
                child: Row(
                  children: [
                    Flexible(
                      flex: 8,
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(10, 8, 14, 8),
                        decoration: BoxDecoration(
                          color: colour,
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(icon, size: 20, color: Colors.white),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                title,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 17,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const Spacer(),
                    // Opens the full camera view.
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.85),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.open_in_full,
                        size: 19,
                        color: Color(0xFF15171B),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
