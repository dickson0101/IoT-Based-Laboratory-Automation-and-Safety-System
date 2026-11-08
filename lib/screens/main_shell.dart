import 'package:flutter/material.dart';

import '../models/lab_models.dart';
import '../state/lab_state.dart';
import '../widgets/alert_interrupt.dart';
import '../widgets/floating_nav_bar.dart';
import '../widgets/ui_kit.dart';
import 'alerts_screen.dart';
import 'camera_detail_screen.dart';
import 'control_screen.dart';
import 'dashboard_screen.dart';
import 'more_screen.dart';
import 'timetable_screen.dart';

/// Hosts the five bottom-navigation destinations, one per job: Home (is the
/// lab all right?), Control, Alerts, Schedule and Settings. Each feature has
/// exactly one place. An IndexedStack keeps each page's state while switching.
///
/// It also watches for a critical alert and interrupts with a dialog, which is
/// what lets the dashboard list alerts below the readings: you never have to be
/// on the right screen to learn something is wrong.
class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _index = 0;

  /// Alerts already raised in a dialog, so one is never shown twice.
  final Set<String> _announced = {};

  bool _dialogOpen = false;
  LabState? _state;

  void _goToTab(int index) => setState(() => _index = index);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final state = LabScope.of(context);
    if (identical(state, _state)) return;
    _state?.removeListener(_checkForCritical);
    _state = state..addListener(_checkForCritical);
    // Announce whatever is already waiting when the app opens.
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkForCritical());
  }

  @override
  void dispose() {
    _state?.removeListener(_checkForCritical);
    super.dispose();
  }

  void _checkForCritical() {
    if (!mounted || _dialogOpen) return;

    final state = _state;
    if (state == null) return;

    final critical = state.alerts.where(
      (a) =>
          a.level == StatusLevel.critical &&
          !a.acknowledged &&
          !a.resolved &&
          !_announced.contains(a.id),
    );
    if (critical.isEmpty) return;

    _announce(critical.first);
  }

  Future<void> _announce(AlertItem alert) async {
    final state = _state;
    if (state == null) return;

    _announced.add(alert.id);
    _dialogOpen = true;

    await showDialog<void>(
      context: context,
      // Deliberately not dismissible by tapping away: a smoke alert should
      // take a decision, not a stray tap.
      barrierDismissible: false,
      builder: (dialogContext) => AlertInterrupt(
        alert: alert,
        onAcknowledge: state.canAcknowledge
            ? () {
                state.acknowledgeAlert(alert);
                Navigator.of(dialogContext).pop();
                showAppSnackBar(
                  context,
                  'Alert acknowledged by ${state.currentUser.name}.',
                );
              }
            : null,
        onViewCamera: () {
          Navigator.of(dialogContext).pop();
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => CameraDetailScreen(
                feed: state.cameras.first,
                checkingAlert: alert,
              ),
            ),
          );
        },
        onDismiss: () => Navigator.of(dialogContext).pop(),
      ),
    );

    _dialogOpen = false;
    // Something else may have arrived while the dialog was open.
    if (mounted) _checkForCritical();
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      DashboardScreen(onOpenAlerts: () => _goToTab(2)),
      const ControlScreen(),
      const AlertsScreen(),
      const TimetableScreen(showBack: false),
      const MoreScreen(),
    ];

    return Scaffold(
      body: IndexedStack(index: _index, children: pages),
      bottomNavigationBar: FloatingNavBar(
        selectedIndex: _index,
        onSelected: _goToTab,
        items: const [
          FloatingNavItem(
            icon: Icons.home_outlined,
            selectedIcon: Icons.home_rounded,
            label: 'Home',
          ),
          FloatingNavItem(
            icon: Icons.tune_outlined,
            selectedIcon: Icons.tune,
            label: 'Control',
          ),
          FloatingNavItem(
            icon: Icons.notifications_outlined,
            selectedIcon: Icons.notifications,
            label: 'Alerts',
          ),
          FloatingNavItem(
            icon: Icons.calendar_month_outlined,
            selectedIcon: Icons.calendar_month,
            label: 'Schedule',
          ),
          FloatingNavItem(
            icon: Icons.settings_outlined,
            selectedIcon: Icons.settings,
            label: 'Settings',
          ),
        ],
      ),
    );
  }
}
