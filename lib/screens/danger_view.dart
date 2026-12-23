import 'package:flutter/material.dart';

import '../logic/lab_time.dart';
import '../models/lab_records.dart';
import '../models/lab_status.dart';
import '../state/lab_state.dart';
import '../theme/app_theme.dart';
import '../widgets/action_feedback.dart';
import '../widgets/camera_view.dart';
import '../widgets/live_camera_view.dart';
import '../widgets/ui_kit.dart';
import 'camera_screen.dart';
import 'devices_screen.dart';

/// Home while an alarm is on: what it is, the latest photo, the readings,
/// and the one next step.
class DangerView extends StatefulWidget {
  const DangerView({super.key});

  @override
  State<DangerView> createState() => _DangerViewState();
}

class _DangerViewState extends State<DangerView> {
  bool _busy = false;

  /// The technician's decision: what it was, then the request to the
  /// board. No waiting for the gas to fall.
  Future<void> _close(LabState lab) async {
    final outcome = await showDialog<CheckOutcome>(
      context: context,
      builder: (_) => const _CloseDialog(),
    );
    if (outcome == null || !mounted) return;
    setState(() => _busy = true);
    await runAction(
      context,
      lab.checkRoom(outcome),
      done: 'Sent. Waiting for the board to accept it.',
    );
    if (mounted) setState(() => _busy = false);
  }

  /// A real problem or fire: High at once.
  Future<void> _raise(LabState lab) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (_) => const _RaiseDialog(),
    );
    if (sure != true || !mounted) return;
    setState(() => _busy = true);
    await runAction(
      context,
      lab.raiseHigh(),
      done: 'Sent. Everybody is told once the board accepts it.',
    );
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final lab = LabScope.of(context);
    final safety = lab.safety;
    if (safety == null) return const SizedBox.shrink();
    final status = lab.status;
    final alert = lab.currentAlert;
    final clear = safety.level == SafetyLevel.clear;
    final high = safety.gas == GasLevel.high;

    final title = safety.smoke && safety.heat
        ? 'Gas and overheating'
        : safety.heat
        ? 'Room too hot'
        : 'Gas: ${safety.gas.label}';
    final told = high
        ? 'Everybody has been told by app, email and WhatsApp.'
        : 'Technicians have been told. It closes by itself once the air is '
              'normal for a minute.';
    final instruction = lab.canHandleAlarms
        ? clear
              ? 'The readings are back to normal. Go and check the room, then '
                    'close the alarm.'
              : high
              ? 'Go to the room and check it. If you see fire, get out and '
                    'call 999.'
              : 'Check the room on the camera or in person, then decide. If '
                    'you see fire, get out and call 999.'
        : 'A technician will check the room. Stay out of the lab. If you see '
              'fire, call 999.';

    final temperature = status?.temperatureC;
    final mv = status?.smokeMilliVolts;

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            liveRegion: true,
            child: Container(
              color: high ? AppTheme.dangerRed : AppTheme.mediumAmber,
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.warning_rounded,
                        color: Colors.white,
                        size: 32,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          title,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 28,
                            height: 1.2,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    [
                      lab.settings.title,
                      if (alert != null)
                        'since ${LabTime.stamp(alert.occurredAt, lab.now)}',
                    ].join(', '),
                    style: const TextStyle(color: Colors.white, fontSize: 17),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    told,
                    style: const TextStyle(color: Colors.white, fontSize: 17),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    instruction,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                GestureDetector(
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const CameraScreen(),
                    ),
                  ),
                  child: Center(
                    // Small enough that the next step stays on the screen.
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 360),
                      // Live on the lab's Wi-Fi; elsewhere the board's
                      // photos, a new one every 10 seconds during an alarm.
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (lab.online && lab.status?.cameraUrl != null)
                            LiveCameraView(
                              key: ValueKey(lab.status!.cameraUrl),
                              url: lab.status!.cameraUrl!,
                              fallback: PhotoView(
                                photo: lab.photo,
                                now: lab.now,
                                aspectRatio: 16 / 10,
                                eventAt: alert?.occurredAt,
                              ),
                            )
                          else
                            PhotoView(
                              photo: lab.photo,
                              now: lab.now,
                              aspectRatio: 16 / 10,
                              eventAt: alert?.occurredAt,
                            ),
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text(
                              'Tap to watch the room. Live on the lab '
                              'Wi-Fi; elsewhere a new photo every 10 s.',
                              textAlign: TextAlign.center,
                              style: AppTheme.label(context),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                DataRow2(
                  label: 'Temperature',
                  value: temperature == null
                      ? 'No reading'
                      : '${temperature.toStringAsFixed(1)} °C',
                  emphasis: true,
                ),
                DataRow2(
                  label: 'Gas',
                  value: mv == null ? 'No reading' : '$mv mV',
                  emphasis: true,
                ),
                Hint('Normal is below ${lab.settings.gasLowMv} mV.'),
                if (safety.fault)
                  Hint(
                    'The gas sensor is not working, so it cannot show that '
                    'the air is clean.',
                    color: Theme.of(context).colorScheme.error,
                  ),
                if (alert != null && alert.acknowledged)
                  DataRow2(
                    label: 'Handling it',
                    value: alert.acknowledgedBy ?? 'Staff',
                  ),
                const SizedBox(height: 8),
                if (lab.canHandleAlarms) ..._actions(lab, safety, alert),
                if (lab.isStaff) ...[
                  // Home is covered, so this is the way to the lights.
                  TextButton.icon(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const DevicesScreen(),
                      ),
                    ),
                    icon: const Icon(Icons.lightbulb_outline),
                    label: const Text('Switch lights'),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _actions(LabState lab, SafetyStatus safety, AlertItem? alert) {
    final close = lab.commandState('roomCheck');
    final raise = lab.commandState('raiseHigh');
    Widget? problem(CommandState state, String refused) =>
        state == CommandState.refused || state == CommandState.noAnswer
        ? Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Hint(
              state == CommandState.refused
                  ? refused
                  : 'The board did not answer. Try again.',
              color: Theme.of(context).colorScheme.error,
            ),
          )
        : null;

    return [
      if (safety.canRaise) ...[
        FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: AppTheme.dangerRed,
            foregroundColor: Colors.white,
          ),
          onPressed: _busy || raise == CommandState.waiting
              ? null
              : () => _raise(lab),
          icon: const Icon(Icons.local_fire_department),
          label: Text(
            raise == CommandState.waiting
                ? 'Waiting for the board'
                : 'Raise to High',
          ),
        ),
        ?problem(raise, 'The board refused it. The alarm may be High already.'),
        const SizedBox(height: 10),
      ],
      FilledButton(
        onPressed: safety.canCheck && !_busy && close != CommandState.waiting
            ? () => _close(lab)
            : null,
        child: Text(
          close == CommandState.waiting
              ? 'Waiting for the board'
              : 'Close alarm',
        ),
      ),
      ?problem(close, 'The board refused it. The alarm may be over already.'),
    ];
  }
}

/// One answer in a dialog: a bordered row with a radio circle, so every
/// choice looks tappable before it is picked, not only the chosen one.
class _Option extends StatelessWidget {
  const _Option({
    required this.icon,
    required this.title,
    required this.selected,
    required this.onTap,
    this.detail,
  });

  final IconData icon;
  final String title;
  final String? detail;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    final muted = AppTheme.muted(context);
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
      side: BorderSide(
        color: selected ? accent : AppTheme.line(context),
        width: selected ? 2 : 1,
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Semantics(
        selected: selected,
        inMutuallyExclusiveGroup: true,
        button: true,
        child: Material(
          color: selected ? accent.withValues(alpha: 0.08) : Colors.transparent,
          shape: shape,
          child: InkWell(
            customBorder: shape,
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
              child: Row(
                children: [
                  Icon(icon, color: selected ? accent : muted),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (detail != null)
                          Text(
                            detail!,
                            style: TextStyle(fontSize: 13, color: muted),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    selected
                        ? Icons.radio_button_checked
                        : Icons.radio_button_unchecked,
                    color: selected ? accent : muted,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A small heading over a group of answers.
class _Question extends StatelessWidget {
  const _Question(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(
      text,
      style: Theme.of(context).textTheme.titleSmall
          ?.copyWith(fontWeight: FontWeight.w700),
    ),
  );
}

/// The send button, and Cancel under it, both full width. Kept in the
/// content: the dialog's own button row cannot stack them.
class _DialogButtons extends StatelessWidget {
  const _DialogButtons({required this.send, this.danger = false});

  final ({String label, VoidCallback? onPressed}) send;
  final bool danger;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SizedBox(height: 8),
      FilledButton(
        style: danger
            ? FilledButton.styleFrom(
                backgroundColor: AppTheme.dangerRed,
                foregroundColor: Colors.white,
              )
            : null,
        onPressed: send.onPressed,
        child: Text(send.label),
      ),
      const SizedBox(height: 4),
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancel'),
      ),
    ],
  );
}

/// What it was: one question (simpler flow, 2026-12-21).
class _CloseDialog extends StatefulWidget {
  const _CloseDialog();

  @override
  State<_CloseDialog> createState() => _CloseDialogState();
}

class _CloseDialogState extends State<_CloseDialog> {
  CheckOutcome? _outcome;

  static (IconData, String) _about(CheckOutcome o) => switch (o) {
    CheckOutcome.real => (
      Icons.local_fire_department_outlined,
      'There was gas or fire, and it is under control',
    ),
    CheckOutcome.falseAlarm => (
      Icons.check_circle_outline,
      'The room is fine; the sensor was wrong',
    ),
    CheckOutcome.test => (
      Icons.science_outlined,
      'Someone was testing the sensor',
    ),
  };

  @override
  Widget build(BuildContext context) {
    final outcome = _outcome;
    return AlertDialog(
      title: const Text('Close the alarm'),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _Question('What was it?'),
          for (final choice in CheckOutcome.values)
            _Option(
              icon: _about(choice).$1,
              title: choice.label,
              detail: _about(choice).$2,
              selected: outcome == choice,
              onTap: () => setState(() => _outcome = choice),
            ),
          const SizedBox(height: 4),
          const Hint(
            'If the gas still reads high, this same gas raises no new '
            'alarm. Gas after the air is normal again is a new alarm.',
          ),
          _DialogButtons(
            send: (
              label: outcome == null ? 'Choose an answer' : 'Close alarm',
              onPressed: outcome == null
                  ? null
                  : () => Navigator.of(context).pop(outcome),
            ),
          ),
        ],
      ),
    );
  }
}

/// High at once: one confirmation, since everybody is told.
class _RaiseDialog extends StatelessWidget {
  const _RaiseDialog();

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Raise to High?'),
    scrollable: true,
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Everybody is told by app, email and WhatsApp, and the cooling '
          'goes off. If you see fire, get out and call 999 first.',
        ),
        _DialogButtons(
          danger: true,
          send: (
            label: 'Raise to High',
            onPressed: () => Navigator.of(context).pop(true),
          ),
        ),
      ],
    ),
  );
}
