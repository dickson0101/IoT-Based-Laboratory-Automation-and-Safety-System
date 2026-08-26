import 'package:flutter/material.dart';

import '../models/lab_models.dart';
import '../state/lab_state.dart';
import '../theme/app_theme.dart';
import '../widgets/ui_kit.dart';
import 'people_screen.dart';

/// Who gets told about an alert, on which channel, and when.
///
/// Recipients are the staff already on the account list rather than one
/// hardcoded contact — a single shared number cannot say who was actually
/// told, which is the thing an alert log needs to record.
class NotificationSettingsScreen extends StatefulWidget {
  const NotificationSettingsScreen({super.key});

  @override
  State<NotificationSettingsScreen> createState() =>
      _NotificationSettingsScreenState();
}

class _NotificationSettingsScreenState
    extends State<NotificationSettingsScreen> {
  bool _inApp = true;
  bool _smokeAlerts = true;
  bool _temperatureAlerts = true;
  bool _offlineAlerts = true;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = AppTheme.muted(context);
    final state = LabScope.of(context);
    final recipients = state.alertRecipients;

    return Scaffold(
      appBar: AppBar(title: const Text('Notification Settings')),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          children: [
            SectionCard(
              title: 'What raises an alert',
              children: ruledList(context, [
                _SwitchRow(
                  label: 'Smoke detected',
                  detail: 'Always sent, whatever the hour.',
                  value: _smokeAlerts,
                  onChanged: (value) => setState(() => _smokeAlerts = value),
                ),
                _SwitchRow(
                  label: 'Temperature threshold',
                  detail: 'When the room passes the warning limit.',
                  value: _temperatureAlerts,
                  onChanged: (value) =>
                      setState(() => _temperatureAlerts = value),
                ),
                _SwitchRow(
                  label: 'Controller offline',
                  detail:
                      'After ${state.offlineGraceMinutes.round()} minutes of '
                      'silence, so one dropped packet is not an alert.',
                  value: _offlineAlerts,
                  onChanged: (value) => setState(() => _offlineAlerts = value),
                ),
              ]),
            ),
            const SizedBox(height: 22),

            // --- offline grace period ---
            SectionCard(
              title: 'Offline grace period',
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Call the controller offline after',
                        style: theme.textTheme.bodyMedium,
                      ),
                    ),
                    Text(
                      '${state.offlineGraceMinutes.round()} min',
                      style: theme.textTheme.titleSmall,
                    ),
                  ],
                ),
                Slider(
                  value: state.offlineGraceMinutes,
                  min: 1,
                  max: 30,
                  divisions: 29,
                  label: '${state.offlineGraceMinutes.round()} min',
                  onChanged: state.canEditLaboratory
                      ? (value) => state.setOfflineGraceMinutes(value)
                      : null,
                ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.info_outline, size: 15, color: muted),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(
                        'WiFi drops for a few seconds all the time. Waiting '
                        'before raising an alert is what keeps the app from '
                        'crying wolf.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: muted,
                          height: 1.45,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 22),

            // --- in-app delivery ---
            SectionCard(
              title: 'On this device',
              children: ruledList(context, [
                _SwitchRow(
                  label: 'In-app alerts',
                  detail:
                      'A critical alert opens on top of whatever you are '
                      'looking at.',
                  value: _inApp,
                  onChanged: (value) => setState(() => _inApp = value),
                ),
              ]),
            ),
            const SizedBox(height: 22),

            // --- recipients ---
            SectionHeader(
              title: 'Who gets told',
              action: state.canManagePeople
                  ? TextButton(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const PeopleScreen(),
                        ),
                      ),
                      child: const Text('People'),
                    )
                  : null,
            ),
            Card(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Column(
                  children: ruledList(context, [
                    for (final user in state.users)
                      _RecipientRow(
                        user: user,
                        editable: state.canManagePeople,
                        onEmail: (value) =>
                            state.setUserChannels(user, email: value),
                        onWhatsApp: (value) =>
                            state.setUserChannels(user, whatsApp: value),
                      ),
                  ]),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.groups_outlined, size: 15, color: muted),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    recipients.isEmpty
                        ? 'Nobody would be told if an alert fired right now.'
                        : '${recipients.length} of ${state.users.length} '
                              'people would be told. Contact details come '
                              'from each account, so nothing is typed twice.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: recipients.isEmpty
                          ? StatusLevel.warning.color(context)
                          : muted,
                      height: 1.45,
                    ),
                  ),
                ),
              ],
            ),
            if (!state.canManagePeople) ...[
              const SizedBox(height: 14),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.lock_outline, size: 15, color: muted),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      'Only an administrator can change who is notified.',
                      style: theme.textTheme.bodySmall?.copyWith(color: muted),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// One person and the channels they are reachable on.
class _RecipientRow extends StatelessWidget {
  const _RecipientRow({
    required this.user,
    required this.editable,
    required this.onEmail,
    required this.onWhatsApp,
  });

  final LabUser user;
  final bool editable;
  final ValueChanged<bool> onEmail;
  final ValueChanged<bool> onWhatsApp;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = AppTheme.muted(context);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(user.name, style: theme.textTheme.titleSmall),
                    const SizedBox(height: 2),
                    Text(
                      user.role.label,
                      style: theme.textTheme.bodySmall?.copyWith(color: muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _ChannelChip(
                icon: Icons.mail_outline,
                label: 'Email',
                detail: user.email,
                selected: user.notifyByEmail,
                enabled: editable,
                onChanged: onEmail,
              ),
              _ChannelChip(
                icon: Icons.chat_outlined,
                label: 'WhatsApp',
                detail: user.canReceiveWhatsApp
                    ? user.phone
                    : 'No number on file',
                selected: user.notifyByWhatsApp,
                // Cannot message a number that does not exist.
                enabled: editable && user.canReceiveWhatsApp,
                onChanged: onWhatsApp,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A toggleable channel, showing the address it would use.
class _ChannelChip extends StatelessWidget {
  const _ChannelChip({
    required this.icon,
    required this.label,
    required this.detail,
    required this.selected,
    required this.enabled,
    required this.onChanged,
  });

  final IconData icon;
  final String label;
  final String detail;
  final bool selected;
  final bool enabled;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final muted = AppTheme.muted(context);
    final on = selected && enabled;

    return Material(
      color: on
          ? scheme.primary.withValues(alpha: 0.14)
          : AppTheme.raised(context),
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: enabled ? () => onChanged(!selected) : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: on ? scheme.primary : muted),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    label,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: on ? scheme.primary : muted,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    detail,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: muted,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 8),
              Icon(
                on ? Icons.check_circle : Icons.circle_outlined,
                size: 15,
                color: on ? scheme.primary : muted.withValues(alpha: 0.6),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.label,
    required this.detail,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final String detail;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = AppTheme.muted(context);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: theme.textTheme.bodyLarge),
                const SizedBox(height: 3),
                Text(
                  detail,
                  style: theme.textTheme.bodySmall?.copyWith(color: muted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Switch(value: value, onChanged: onChanged),
        ],
      ),
    );
  }
}
