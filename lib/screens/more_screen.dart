import 'package:flutter/material.dart';

import '../data/app_auth.dart';
import '../models/lab_models.dart';
import '../state/lab_state.dart';
import '../theme/app_theme.dart';
import '../widgets/ui_kit.dart';
import 'diagnostics_screen.dart';
import 'history_screen.dart';
import 'laboratory_info_screen.dart';
import 'login_screen.dart';
import 'notification_settings_screen.dart';
import 'lab_settings_screen.dart';
import 'people_screen.dart';
import 'threshold_settings_screen.dart';
import 'timetable_screen.dart';

/// Menu page giving access to the secondary screens.
class MoreScreen extends StatelessWidget {
  const MoreScreen({super.key});

  void _open(BuildContext context, Widget page) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
  }

  Future<void> _signOut(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Sign out?'),
        content: const Text('You will be returned to the sign-in screen.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Sign out'),
          ),
        ],
      ),
    );

    if (confirmed != true || !context.mounted) return;
    await AuthScope.of(context).signOut();
    if (!context.mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => const LoginScreen()),
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = AppTheme.muted(context);

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            const PageHeading(title: 'Profile'),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                children: [
                  _AccountCard(
                    onManagePeople: () => _open(context, const PeopleScreen()),
                  ),
                  const SizedBox(height: 28),
                  // Grouped by what a person comes here to do; one line per
                  // item, the icon and title say enough.
                  SectionCard(
                    title: 'Laboratory',
                    padding: EdgeInsets.zero,
                    children: ruledList(context, [
                      _MenuTile(
                        icon: Icons.meeting_room_outlined,
                        title: 'Laboratory Information',
                        hue: AppHue.blue,
                        onTap: () =>
                            _open(context, const LaboratoryInfoScreen()),
                      ),
                      _MenuTile(
                        icon: Icons.calendar_month_outlined,
                        title: 'Timetable',
                        hue: AppHue.purple,
                        onTap: () => _open(context, const TimetableScreen()),
                      ),
                      _MenuTile(
                        icon: Icons.people_outline,
                        title: 'People',
                        hue: AppHue.teal,
                        onTap: () => _open(context, const PeopleScreen()),
                      ),
                    ]),
                  ),
                  const SizedBox(height: 28),
                  SectionCard(
                    title: 'Records',
                    padding: EdgeInsets.zero,
                    children: ruledList(context, [
                      _MenuTile(
                        icon: Icons.history,
                        title: 'History and Logs',
                        hue: AppHue.indigo,
                        onTap: () => _open(context, const HistoryScreen()),
                      ),
                      _MenuTile(
                        icon: Icons.report_problem_outlined,
                        title: 'Diagnostics',
                        hue: AppHue.orange,
                        onTap: () => _open(context, const DiagnosticsScreen()),
                      ),
                    ]),
                  ),
                  const SizedBox(height: 28),
                  SectionCard(
                    title: 'Settings',
                    padding: EdgeInsets.zero,
                    children: ruledList(context, [
                      _MenuTile(
                        icon: Icons.edit_outlined,
                        title: 'Laboratory Settings',
                        hue: AppHue.blue,
                        onTap: () => _open(context, const LabSettingsScreen()),
                      ),
                      _MenuTile(
                        icon: Icons.tune_outlined,
                        title: 'Threshold Settings',
                        hue: AppHue.rose,
                        onTap: () =>
                            _open(context, const ThresholdSettingsScreen()),
                      ),
                      _MenuTile(
                        icon: Icons.notifications_outlined,
                        title: 'Notification Settings',
                        hue: AppHue.pink,
                        onTap: () =>
                            _open(context, const NotificationSettingsScreen()),
                      ),
                    ]),
                  ),
                  const SizedBox(height: 28),
                  Card(
                    child: _MenuTile(
                      icon: Icons.logout,
                      title: 'Sign out',
                      destructive: true,
                      onTap: () => _signOut(context),
                    ),
                  ),
                  const SizedBox(height: 22),
                  Center(
                    child: Text(
                      'Smart Lab · Version 1.0.0',
                      style: theme.textTheme.bodySmall?.copyWith(color: muted),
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
    this.hue = AppHue.blue,
    this.destructive = false,
  });

  final IconData icon;
  final String title;
  final VoidCallback onTap;

  /// Tells the items apart at a glance.
  final AppHue hue;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final muted = AppTheme.muted(context);
    final color = destructive ? scheme.error : AppTheme.hue(context, hue);

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, size: 22, color: color),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                title,
                style: theme.textTheme.bodyLarge?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: destructive ? scheme.error : scheme.onSurface,
                ),
              ),
            ),
            if (!destructive) Icon(Icons.chevron_right, size: 26, color: muted),
          ],
        ),
      ),
    );
  }
}

/// The signed-in account, with its role and a way to switch or manage people.
class _AccountCard extends StatelessWidget {
  const _AccountCard({required this.onManagePeople});

  final VoidCallback onManagePeople;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final muted = AppTheme.muted(context);
    final state = LabScope.of(context);
    final user = state.currentUser;

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 14, 10, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 24,
                  backgroundColor: scheme.primary,
                  child: Text(
                    user.initials,
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: scheme.onPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(user.name, style: theme.textTheme.titleMedium),
                      const SizedBox(height: 2),
                      Text(
                        user.email,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 13),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
              decoration: BoxDecoration(
                color: AppTheme.raised(context),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  Icon(
                    switch (user.role) {
                      UserRole.administrator => Icons.shield_outlined,
                      UserRole.technician => Icons.build_outlined,
                      UserRole.viewer => Icons.visibility_outlined,
                    },
                    size: 20,
                    color: scheme.primary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      user.role.label,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: onManagePeople,
                child: const Text('Switch account'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
