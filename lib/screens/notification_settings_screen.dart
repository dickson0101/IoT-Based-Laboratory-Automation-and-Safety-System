import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import '../data/phone_alerts.dart';
import '../data/notify_store.dart';
import '../models/lab_models.dart';
import '../state/lab_state.dart';
import '../theme/app_theme.dart';
import '../widgets/action_feedback.dart';
import '../widgets/ui_kit.dart';

/// Who the board messages by email and WhatsApp when something goes wrong.
/// An administrator ticks people; students are never on it.
class NotificationSettingsScreen extends StatefulWidget {
  const NotificationSettingsScreen({super.key, this.preview});

  /// A fixed list, for tests and the layout preview.
  final NotifyList? preview;

  @override
  State<NotificationSettingsScreen> createState() =>
      _NotificationSettingsScreenState();
}

class _NotificationSettingsScreenState
    extends State<NotificationSettingsScreen> {
  bool _loading = true;
  bool _failed = false;
  bool _busy = false;
  final Set<String> _email = {};
  final Set<String> _whatsapp = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final preview = widget.preview;
    if (preview != null || Firebase.apps.isEmpty) {
      _take(preview ?? const NotifyList());
      return;
    }
    try {
      final list = await loadNotifyList();
      if (mounted) _take(list ?? const NotifyList());
    } catch (error) {
      debugPrint('Recipients not loaded: $error');
      if (mounted) {
        setState(() {
          _loading = false;
          _failed = true;
        });
      }
    }
  }

  void _take(NotifyList list) => setState(() {
    _loading = false;
    _email
      ..clear()
      ..addAll(list.email);
    _whatsapp
      ..clear()
      ..addAll(list.whatsapp);
  });

  /// WhatsApp needs a number: add it to the person's profile here.
  Future<void> _addPhone(LabState lab, LabUser user) async {
    final controller = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('WhatsApp number for ${user.name}'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.phone,
          decoration: const InputDecoration(
            labelText: 'Malaysian mobile number',
            hintText: '012-345 6789',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(controller.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (text == null || !mounted) return;
    final phone = NotifyList.cleanPhone(text);
    if (phone == null) {
      showMessage(ScaffoldMessenger.of(context), NotifyList.phoneHint);
      return;
    }
    final saved = await runAction(
      context,
      lab.saveUser(user.copyWith(phone: phone)),
      done: 'Number saved.',
    );
    if (saved && mounted) setState(() => _whatsapp.add(user.id));
  }

  Future<void> _save(LabState lab) async {
    setState(() => _busy = true);
    await runAction(
      context,
      saveNotifyList(
        NotifyList(email: {..._email}, whatsapp: {..._whatsapp}),
        lab.users,
        byName: lab.me?.name ?? '',
      ),
      done: 'Saved.',
    );
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final lab = LabScope.of(context);
    final people =
        [
          for (final u in lab.users)
            if (NotifyList.canReceive(u)) u,
        ]..sort((a, b) {
          final byRole = a.role.index.compareTo(b.role.index);
          return byRole != 0 ? byRole : a.name.compareTo(b.name);
        });

    return Scaffold(
      appBar: AppBar(title: const Text('Notifications')),
      body: SafeArea(
        top: false,
        child: !lab.isAdmin
            ? ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
                children: const [PhoneAlertsCard()],
              )
            : _loading
            ? const Center(child: CircularProgressIndicator())
            : _failed
            ? const EmptyState(
                icon: Icons.cloud_off_outlined,
                title: 'Not loaded',
                message: 'Check the connection and open this page again.',
              )
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
                children: [
                  const PhoneAlertsCard(),
                  const SizedBox(height: 18),
                  const _Header(),
                  if (people.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 24),
                      child: Text('No staff yet.'),
                    ),
                  for (final u in people)
                    _PersonRow(
                      user: u,
                      onAddPhone: () => _addPhone(lab, u),
                      email: _email.contains(u.id),
                      whatsapp: _whatsapp.contains(u.id),
                      onEmail: (on) => setState(
                        () => on ? _email.add(u.id) : _email.remove(u.id),
                      ),
                      onWhatsapp: (on) => setState(
                        () => on ? _whatsapp.add(u.id) : _whatsapp.remove(u.id),
                      ),
                    ),
                  const SizedBox(height: 20),
                  FilledButton(
                    onPressed: _busy ? null : () => _save(lab),
                    child: Text(_busy ? 'Saving' : 'Save'),
                  ),
                ],
              ),
      ),
    );
  }
}

const double _switchColumn = 76;

class _Header extends StatelessWidget {
  const _Header();

  @override
  Widget build(BuildContext context) {
    final style = AppTheme.label(context).copyWith(fontWeight: FontWeight.w700);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          const Expanded(child: SizedBox()),
          SizedBox(
            width: _switchColumn,
            child: Text('Email', textAlign: TextAlign.center, style: style),
          ),
          SizedBox(
            width: _switchColumn,
            child: Text('WhatsApp', textAlign: TextAlign.center, style: style),
          ),
        ],
      ),
    );
  }
}

class _PersonRow extends StatelessWidget {
  const _PersonRow({
    required this.user,
    required this.onAddPhone,
    required this.email,
    required this.whatsapp,
    required this.onEmail,
    required this.onWhatsapp,
  });

  final LabUser user;
  final VoidCallback onAddPhone;
  final bool email, whatsapp;
  final ValueChanged<bool> onEmail, onWhatsapp;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasEmail = NotifyList.cleanEmail(user.email) != null;
    final hasPhone = NotifyList.cleanPhone(user.phone) != null;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: AppTheme.line(context))),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  user.name,
                  style: theme.textTheme.titleSmall,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(user.role.label, style: AppTheme.label(context)),
                if (!hasPhone)
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(0, 36),
                      alignment: Alignment.centerLeft,
                    ),
                    onPressed: onAddPhone,
                    icon: const Icon(Icons.add_call, size: 18),
                    label: const Text('Add phone'),
                  ),
              ],
            ),
          ),
          SizedBox(
            width: _switchColumn,
            child: Switch(
              value: email && hasEmail,
              onChanged: hasEmail ? onEmail : null,
            ),
          ),
          SizedBox(
            width: _switchColumn,
            child: Switch(
              value: whatsapp && hasPhone,
              onChanged: hasPhone ? onWhatsapp : null,
            ),
          ),
        ],
      ),
    );
  }
}

/// This phone: a notification when someone books the lab, app open or not.
class PhoneAlertsCard extends StatefulWidget {
  const PhoneAlertsCard({super.key});

  @override
  State<PhoneAlertsCard> createState() => PhoneAlertsCardState();
}

class PhoneAlertsCardState extends State<PhoneAlertsCard>
    with WidgetsBindingObserver {
  bool? _on;
  bool _busy = false;
  bool _running = false;
  bool _unrestricted = true;
  String? _report;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _check();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Back from the phone settings: look again.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _check();
  }

  Future<void> _check() async {
    final on = await PhoneAlerts.isOn();
    final running = await PhoneAlerts.isRunning();
    final unrestricted = await PhoneAlerts.isUnrestricted();
    final report = await PhoneAlerts.lastReport();
    if (!mounted) return;
    setState(() {
      _on = on;
      _running = running;
      _unrestricted = unrestricted;
      _report = report;
    });
  }

  Future<void> _set(bool on) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    String? problem;
    if (on) {
      problem = await PhoneAlerts.turnOn();
    } else {
      await PhoneAlerts.turnOff();
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (problem == null) _on = on;
    });
    // The service takes a moment to start.
    Future<void>.delayed(const Duration(seconds: 2), _check);
    if (on && problem == null && !_unrestricted) {
      await PhoneAlerts.askUnrestricted();
    }
    showMessage(
      messenger,
      problem ??
          (on
              ? 'This phone will notify you of new bookings.'
              : 'Booking notifications are off on this phone.'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final supported = PhoneAlerts.supported;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.notifications_active_outlined,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Background notifications',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Switch(
                  key: const ValueKey('phoneAlerts'),
                  value: _on ?? false,
                  onChanged: !supported || _on == null || _busy ? null : _set,
                ),
              ],
            ),
            if (supported && _on == true) ...[
              const SizedBox(height: 4),
              _StatusLine(
                ok: _running,
                text: _running
                    ? 'Running'
                    : 'Not running: turn it off and on again',
              ),
              _StatusLine(
                ok: _unrestricted,
                text: _unrestricted
                    ? 'Runs with the screen off'
                    : 'May stop when the screen is off',
              ),
              if (!_unrestricted)
                Padding(
                  padding: const EdgeInsets.only(top: 6, right: 8),
                  child: FilledButton.tonalIcon(
                    onPressed: PhoneAlerts.askUnrestricted,
                    icon: const Icon(Icons.battery_charging_full),
                    label: const Text('Let it run with the screen off'),
                  ),
                ),
              if (_report case final report?)
                Padding(
                  padding: const EdgeInsets.only(top: 6, right: 8),
                  child: Text('Last: $report', style: AppTheme.label(context)),
                ),
              if (_running)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () {
                      PhoneAlerts.sendTest();
                      showMessage(
                        ScaffoldMessenger.of(context),
                        'A test notification should appear in a few '
                        'seconds. If not, the watcher is not running.',
                      );
                      Future<void>.delayed(const Duration(seconds: 4), _check);
                    },
                    icon: const Icon(Icons.notifications_outlined, size: 18),
                    label: const Text('Send a test'),
                  ),
                ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: PhoneAlerts.openAppSettings,
                  icon: const Icon(Icons.settings_outlined, size: 18),
                  label: const Text('Phone settings'),
                ),
              ),
            ],
            if (!supported)
              Text('Only in the Android app.', style: AppTheme.label(context)),
          ],
        ),
      ),
    );
  }
}

/// A tick or a warning, and what it means.
class _StatusLine extends StatelessWidget {
  const _StatusLine({required this.ok, required this.text});

  final bool ok;
  final String text;

  @override
  Widget build(BuildContext context) {
    final color = ok ? const Color(0xFF1F9D55) : const Color(0xFFB26A00);
    return Padding(
      padding: const EdgeInsets.only(top: 4, right: 8),
      child: Row(
        children: [
          Icon(
            ok ? Icons.check_circle : Icons.warning_amber_rounded,
            color: color,
            size: 18,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(color: color, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}
