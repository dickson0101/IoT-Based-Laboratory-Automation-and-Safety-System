import 'package:flutter/material.dart';

import '../logic/lab_time.dart';
import '../models/lab_records.dart';
import '../models/lab_status.dart';
import '../state/lab_state.dart';
import '../theme/app_theme.dart';
import '../widgets/action_feedback.dart';
import '../widgets/camera_view.dart';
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

  Future<void> _handle(LabState lab, AlertItem alert) async {
    setState(() => _busy = true);
    await runAction(context, lab.acknowledge(alert));
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _check(LabState lab) async {
    final outcome = await showDialog<CheckOutcome>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('What was it?'),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final choice in CheckOutcome.values)
              ListTile(
                title: Text(choice.label),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(dialogContext).pop(choice),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
        ],
      ),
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

  @override
  Widget build(BuildContext context) {
    final lab = LabScope.of(context);
    final safety = lab.safety;
    if (safety == null) return const SizedBox.shrink();
    final status = lab.status;
    final alert = lab.currentAlert;
    final clear = safety.level == SafetyLevel.clear;

    final title = clear
        ? 'Check the room'
        : safety.smoke && safety.heat
        ? 'Smoke and overheating'
        : safety.heat
        ? 'Room too hot'
        : 'Smoke detected';
    final instruction = clear
        ? 'The readings have recovered. Cooling stays off until someone '
              'checks the room.'
        : lab.isStaff
        ? 'Check the room safely. If you see fire, get out and call 999.'
        : 'Stay out of the lab and tell staff. If you see fire, call 999.';

    final temperature = status?.temperatureC;
    final mv = status?.smokeMilliVolts;

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            liveRegion: true,
            child: Container(
              color: AppTheme.dangerRed,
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
                    instruction,
                    style: const TextStyle(color: Colors.white, fontSize: 17),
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
                      child: PhotoView(
                        photo: lab.photo,
                        now: lab.now,
                        aspectRatio: 16 / 10,
                        eventAt: alert?.occurredAt,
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
                  label: 'Smoke',
                  value: mv == null ? 'No reading' : '$mv mV',
                  emphasis: true,
                ),
                const Hint('Normal is below 1000 mV.'),
                if (safety.fault)
                  Hint(
                    'The smoke sensor is not working, so it cannot show that '
                    'the air is clean.',
                    color: Theme.of(context).colorScheme.error,
                  ),
                if (alert != null && alert.acknowledged)
                  DataRow2(
                    label: 'Handling it',
                    value: alert.acknowledgedBy ?? 'Staff',
                  ),
                const SizedBox(height: 8),
                if (lab.isStaff) ...[
                  ..._actions(lab, safety, alert),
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
    final request = lab.commandState('roomCheck');
    final waiting = request == CommandState.waiting;
    final canHandle = alert != null && !alert.acknowledged;

    return [
      if (canHandle && !safety.canCheck)
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: AppTheme.dangerRed,
            foregroundColor: Colors.white,
          ),
          onPressed: _busy ? null : () => _handle(lab, alert),
          child: const Text("I'll handle it"),
        )
      else ...[
        FilledButton(
          onPressed: safety.canCheck && !_busy && !waiting
              ? () => _check(lab)
              : null,
          child: Text(waiting ? 'Waiting for the board' : 'Room checked'),
        ),
        if (!safety.canCheck) ...[
          const SizedBox(height: 8),
          const Hint(
            'Available once the board sees normal readings for a minute.',
          ),
        ],
        if (request == CommandState.refused ||
            request == CommandState.noAnswer) ...[
          const SizedBox(height: 8),
          Hint(
            request == CommandState.refused
                ? 'The board refused it. Wait for normal readings and try '
                      'again.'
                : 'The board did not answer. Try again.',
            color: Theme.of(context).colorScheme.error,
          ),
        ],
      ],
    ];
  }
}
