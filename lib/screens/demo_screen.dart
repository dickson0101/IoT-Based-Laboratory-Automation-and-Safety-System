import 'package:flutter/material.dart';

import '../logic/lab_time.dart';
import '../state/lab_state.dart';
import '../widgets/action_feedback.dart';

/// Demo mode, for showing automation without waiting 15 minutes. The board
/// runs it, marks what it records, and switches it off by itself.
class DemoScreen extends StatefulWidget {
  const DemoScreen({super.key});

  @override
  State<DemoScreen> createState() => _DemoScreenState();
}

class _DemoScreenState extends State<DemoScreen> {
  /// -1 is the real time.
  int _minute = -1;

  @override
  Widget build(BuildContext context) {
    final lab = LabScope.of(context);
    final demo = lab.online ? lab.status?.demo : null;
    final active = demo?.active ?? false;
    final request = lab.commandState('demo');
    final waiting = request == CommandState.waiting;
    final canStart = lab.safety != null && !lab.safety!.isAlarm && !waiting;
    final closing = lab.settings.openToMinute;
    final choices = <int, String>{
      -1: 'The real time',
      7 * 60 + 45: '7:45 am, before the first class',
      closing: '${LabTime.clock(closing)}, closing time',
    };

    return Scaffold(
      appBar: AppBar(title: const Text('Demo mode')),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: [
            const Text(
              'Automation waits 20 seconds instead of 15 minutes. Safety '
              'times do not change. It switches itself off after 10 minutes.',
            ),
            const SizedBox(height: 20),
            if (active) ...[
              Text(
                'Demo mode is on',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              if (demo?.until case final until?)
                Hint('Ends ${LabTime.stamp(until, lab.now)}'),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: waiting
                    ? null
                    : () => runAction(context, lab.setDemo(on: false)),
                child: const Text('Stop demo mode'),
              ),
            ] else ...[
              DropdownButtonFormField<int>(
                initialValue: choices.containsKey(_minute) ? _minute : -1,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Pretend it is'),
                items: [
                  for (final entry in choices.entries)
                    DropdownMenuItem(
                      value: entry.key,
                      child: Text(entry.value, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (value) => setState(() => _minute = value ?? -1),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: canStart
                    ? () => runAction(
                        context,
                        lab.setDemo(on: true, minute: _minute),
                      )
                    : null,
                child: Text(waiting ? 'Waiting for the board' : 'Start'),
              ),
              if (lab.safety == null) ...[
                const SizedBox(height: 8),
                const Hint('The board must be online.'),
              ],
            ],
            if (request == CommandState.refused ||
                request == CommandState.noAnswer) ...[
              const SizedBox(height: 8),
              Hint(
                request == CommandState.refused
                    ? 'The board refused it. Demo mode cannot start during '
                          'an alarm.'
                    : 'The board did not answer.',
                color: Theme.of(context).colorScheme.error,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
