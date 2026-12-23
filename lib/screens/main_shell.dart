import 'dart:async';

import 'package:flutter/material.dart';

import '../models/lab_models.dart';
import '../state/lab_state.dart';
import '../widgets/ui_kit.dart';
import 'alerts_screen.dart';
import 'camera_screen.dart';
import 'home_screen.dart';
import 'more_screen.dart';
import 'timetable_screen.dart';

/// Hosts the pages: Home, Camera, Alerts, Schedule and Settings; students
/// see only Home, Schedule and Settings.
///
/// Every new alarm brings Home to the front, so nobody has to be on the
/// right page to learn the lab is in danger. Until the account's profile has
/// loaded none of the pages exist, so nobody sees data or controls that are
/// not theirs.
class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _index = 0;
  LabState? _state;
  Timer? _tick;

  /// The alarm already brought to the front.
  String? _shownAlarm;

  @override
  void initState() {
    super.initState();
    // Lets "offline" and "no answer" appear without a new upload.
    _tick = Timer.periodic(const Duration(seconds: 5), (_) => _state?.tick());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final state = LabScope.of(context);
    if (identical(state, _state)) return;
    _state?.removeListener(_watchForAlarm);
    _state = state..addListener(_watchForAlarm);
    WidgetsBinding.instance.addPostFrameCallback((_) => _watchForAlarm());
  }

  @override
  void dispose() {
    _tick?.cancel();
    _state?.removeListener(_watchForAlarm);
    super.dispose();
  }

  void _watchForAlarm() {
    final state = _state;
    if (!mounted || state == null || state.account != AccountState.ready) {
      return;
    }
    final safety = state.safety;
    if (safety == null || !safety.isAlarm || safety.eventId == _shownAlarm) {
      return;
    }
    _shownAlarm = safety.eventId;
    Navigator.of(context).popUntil((route) => route.isFirst);
    setState(() => _index = 0);
  }

  @override
  Widget build(BuildContext context) {
    final state = LabScope.of(context);
    if (state.account != AccountState.ready) {
      return _AccountGate(state: state);
    }

    // Students book the room and see if it is safe; the camera and the
    // alarm list are for the people who look after the lab.
    final student = state.me?.role == UserRole.student;
    final tabs = [
      _Tab.home,
      if (!student) _Tab.camera,
      if (!student) _Tab.alerts,
      _Tab.schedule,
      _Tab.settings,
    ];
    final index = _index.clamp(0, tabs.length - 1);
    final current = tabs[index];

    return Scaffold(
      body: IndexedStack(
        index: index,
        children: [
          for (final tab in tabs)
            switch (tab) {
              _Tab.home => const HomeScreen(),
              // Built only while it is open: the live view keeps asking the
              // board for pictures, and the camera warms up while it does.
              _Tab.camera =>
                current == _Tab.camera
                    ? const CameraScreen()
                    : const SizedBox.shrink(),
              _Tab.alerts => AlertsScreen(
                onOpenHome: () => setState(() => _index = 0),
              ),
              _Tab.schedule => const TimetableScreen(),
              _Tab.settings => const MoreScreen(),
            },
        ],
      ),
      // Short labels side by side: very large text is capped a little here
      // so none breaks in two. The pages themselves are not capped.
      bottomNavigationBar: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.2,
        child: NavigationBar(
          selectedIndex: index,
          onDestinationSelected: (i) => setState(() => _index = i),
          destinations: [
            for (final tab in tabs)
              switch (tab) {
                _Tab.home => NavigationDestination(
                  icon: Badge(
                    isLabelVisible:
                        state.look == HomeLook.danger && current != _Tab.home,
                    child: const Icon(Icons.home_outlined),
                  ),
                  selectedIcon: const Icon(Icons.home_rounded),
                  label: 'Home',
                ),
                _Tab.camera => const NavigationDestination(
                  icon: Icon(Icons.videocam_outlined),
                  selectedIcon: Icon(Icons.videocam),
                  label: 'Camera',
                ),
                _Tab.alerts => NavigationDestination(
                  icon: Badge.count(
                    count: alertsNowCount(state),
                    isLabelVisible: alertsNowCount(state) > 0,
                    child: const Icon(Icons.notifications_outlined),
                  ),
                  selectedIcon: Badge.count(
                    count: alertsNowCount(state),
                    isLabelVisible: alertsNowCount(state) > 0,
                    child: const Icon(Icons.notifications),
                  ),
                  label: 'Alerts',
                ),
                _Tab.schedule => const NavigationDestination(
                  icon: Icon(Icons.calendar_month_outlined),
                  selectedIcon: Icon(Icons.calendar_month),
                  label: 'Schedule',
                ),
                _Tab.settings => const NavigationDestination(
                  icon: Icon(Icons.settings_outlined),
                  selectedIcon: Icon(Icons.settings),
                  label: 'Settings',
                ),
              },
          ],
        ),
      ),
    );
  }
}

enum _Tab { home, camera, alerts, schedule, settings }

/// Stands in for the app until the account may use it.
class _AccountGate extends StatelessWidget {
  const _AccountGate({required this.state});

  final LabState state;

  @override
  Widget build(BuildContext context) {
    final failed = state.failedLoads.contains('profile');
    final (title, message) = switch (state.account) {
      AccountState.noProfile => (
        'This account has no access',
        'Ask an administrator of the lab to add you.',
      ),
      AccountState.unknownRole => (
        "This account's role is not valid",
        'Ask an administrator to set it to Administrator, '
            'Lecturer, Technician or Student.',
      ),
      _ => (
        failed ? 'Your account could not be loaded' : 'Loading your account',
        failed
            ? 'Check the internet connection. It retries by itself.'
            : 'One moment.',
      ),
    };

    return Scaffold(
      body: SafeArea(
        child: EmptyState(
          icon: Icons.person_outline,
          title: title,
          message: message,
          action: TextButton(
            onPressed: () => signOutNow(context),
            child: const Text('Sign out'),
          ),
        ),
      ),
    );
  }
}
