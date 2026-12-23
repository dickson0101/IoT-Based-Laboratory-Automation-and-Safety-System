import 'package:flutter/material.dart';

import '../data/app_auth.dart';
import '../models/lab_models.dart';
import '../state/lab_state.dart';
import '../theme/app_theme.dart';
import '../widgets/action_feedback.dart';
import '../widgets/my_lab_card.dart';
import '../widgets/ui_kit.dart';
import 'automation_settings_screen.dart';
import 'booking_requests_screen.dart';
import 'demo_screen.dart';
import 'device_setup_screen.dart';
import 'health_screen.dart';
import 'lab_settings_screen.dart';
import 'login_screen.dart';
import 'notification_settings_screen.dart';
import 'people_screen.dart';
import 'profile_screen.dart';
import 'report_problem_screen.dart';
import 'report_screen.dart';

Future<void> confirmSignOut(BuildContext context) async {
  final yes = await confirmAction(
    context,
    title: 'Sign out?',
    message: 'You will be returned to the sign-in screen.',
    action: 'Sign out',
  );
  if (!yes || !context.mounted) return;
  await signOutNow(context);
}

Future<void> signOutNow(BuildContext context) async {
  final auth = AuthScope.of(context);
  final navigator = Navigator.of(context);
  await auth.signOut();
  navigator.pushAndRemoveUntil(
    MaterialPageRoute<void>(builder: (_) => const LoginScreen()),
    (route) => false,
  );
}

/// The Settings tab. Each role only sees what it can use: staff and
/// students have their own account; administrators everything else.
class MoreScreen extends StatelessWidget {
  const MoreScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final lab = LabScope.of(context);

    Widget tile(IconData icon, String title, String subtitle, Widget page) =>
        _MenuTile(
          icon: icon,
          title: title,
          subtitle: subtitle,
          onTap: () =>
              Navigator.of(context)
                  .push(MaterialPageRoute<void>(builder: (_) => page)),
        );

    Widget group(String title, List<Widget> tiles) => Padding(
      padding: const EdgeInsets.only(top: 28),
      child: SectionCard(
        title: title,
        padding: EdgeInsets.zero,
        children: ruledList(context, tiles),
      ),
    );

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            const PageHeading(title: 'Settings'),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                children: [
                  if (lab.me case final me?) _AccountCard(user: me),
                  if (!lab.isStaff) ...[
                    const MyLabCard(),
                    group('Help', [
                      tile(
                        Icons.notifications_active_outlined,
                        'Notifications',
                        'Alarms and your bookings, on this phone',
                        const NotificationSettingsScreen(),
                      ),
                      if (lab.isTechnician)
                        tile(
                          Icons.build_circle_outlined,
                          'Equipment health',
                          'What needs repair',
                          const HealthScreen(),
                        )
                      else
                        tile(
                          Icons.report_problem_outlined,
                          'Report a problem',
                          'Something broken or unsafe in the lab',
                          const ReportProblemScreen(),
                        ),
                    ]),
                  ],
                  if (lab.isStaff)
                    group('Records', [
                      tile(
                        Icons.insights_outlined,
                        'Report and readings',
                        'Room use and temperature by day, week, month or '
                            'year; every reading; slide or Excel',
                        const ReportScreen(),
                      ),
                      tile(
                        Icons.build_circle_outlined,
                        'Equipment health',
                        'What needs repair',
                        const HealthScreen(),
                      ),
                      if (!lab.isAdmin)
                        tile(
                          Icons.people_outline,
                          'People',
                          'Who has access',
                          const PeopleScreen(),
                        ),
                    ]),
                  if (lab.isAdmin) ...[
                    group('Laboratory', [
                      tile(
                        Icons.meeting_room_outlined,
                        'Laboratory',
                        'Name, room and booking rules',
                        const LabSettingsScreen(),
                      ),
                      tile(
                        Icons.event_available_outlined,
                        'Booking requests',
                        lab.waitingRequests.isEmpty
                            ? 'None waiting'
                            : '${lab.waitingRequests.length} waiting',
                        const BookingRequestsScreen(),
                      ),
                      tile(
                        Icons.people_outline,
                        'People',
                        'Who can sign in and what they can do',
                        const PeopleScreen(),
                      ),
                      tile(
                        Icons.power_outlined,
                        'Devices',
                        'Names and the outputs they use',
                        const DeviceSetupScreen(),
                      ),
                    ]),
                    group('Automation and alerts', [
                      tile(
                        Icons.tune_outlined,
                        'Thresholds',
                        'Waiting times and alarm levels',
                        const AutomationSettingsScreen(),
                      ),
                      tile(
                        Icons.notifications_outlined,
                        'Notifications',
                        'Who gets email and WhatsApp',
                        const NotificationSettingsScreen(),
                      ),
                      tile(
                        Icons.play_circle_outline,
                        'Demo mode',
                        'How to show each function, with 20-second waits',
                        const DemoScreen(),
                      ),
                    ]),
                  ],
                  const SizedBox(height: 28),
                  Card(
                    child: _MenuTile(
                      icon: Icons.logout,
                      title: 'Sign out',
                      destructive: true,
                      onTap: () => confirmSignOut(context),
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

class _MenuTile extends StatelessWidget {
  const _MenuTile({
    required this.icon,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.destructive = false,
  });

  final IconData icon;
  final String title;

  /// One plain line on what the page is for.
  final String? subtitle;
  final VoidCallback onTap;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final muted = AppTheme.muted(context);

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
        child: Row(
          children: [
            Icon(icon, size: 24, color: destructive ? scheme.error : muted),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: destructive ? scheme.error : scheme.onSurface,
                    ),
                  ),
                  if (subtitle case final text?) ...[
                    const SizedBox(height: 2),
                    Hint(text),
                  ],
                ],
              ),
            ),
            if (!destructive) Icon(Icons.chevron_right, size: 24, color: muted),
          ],
        ),
      ),
    );
  }
}

/// The signed-in account and its role.
class _AccountCard extends StatelessWidget {
  const _AccountCard({required this.user});

  final LabUser user;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => ProfileScreen.open(context),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              UserAvatar(user: user, highlighted: true, radius: 24),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(user.name, style: theme.textTheme.titleMedium),
                    Text(
                      user.email,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: AppTheme.muted(context),
                      ),
                    ),
                    Text(
                      user.role.label,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: theme.colorScheme.primary,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right),
            ],
          ),
        ),
      ),
    );
  }
}
