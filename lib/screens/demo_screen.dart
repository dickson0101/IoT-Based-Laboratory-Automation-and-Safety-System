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
              'Automation waits 20 seconds instead of 15 minutes, and the '
              'board updates the app every second instead of every 15. '
              'Safety times do not change. It switches itself off after 10 '
              'minutes, so the free daily database limit is not used up.',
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
            const SizedBox(height: 28),
            Text(
              'What the system does, and how to show it',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            for (final step in _guide) _GuideRow(step: step),
          ],
        ),
      ),
    );
  }
}

/// One thing the system does, and what to do in front of an audience to
/// show it.
typedef _Step = ({IconData icon, String title, String how});

const List<_Step> _guide = [
  (
    icon: Icons.local_fire_department_outlined,
    title: 'Smoke alarm',
    how:
        'Let a little gas out of an unlit lighter next to the smoke sensor '
        "for 2 seconds. The phone turns red; press \"I'll handle it\". Safety "
        'is never shortened by demo mode.',
  ),
  (
    icon: Icons.lightbulb_outline,
    title: 'Lights follow people',
    how:
        'Stand in front of the box: the lights come on and the radar or PIR '
        'cell on Home lights up. Step away: they go off after 20 seconds. '
        'Switch the fan off first, because the radar sees a running fan as '
        'a person.',
  ),
  (
    icon: Icons.ac_unit,
    title: 'Cooling before a class',
    how:
        'Start demo mode pretending it is 7:45 am. Cooling starts before the '
        'first class; the lights wait until someone is in.',
  ),
  (
    icon: Icons.touch_app_outlined,
    title: 'Control from the phone',
    how:
        'On Home, tap a light tile. The LED in the box follows within about '
        '10 seconds.',
  ),
  (
    icon: Icons.videocam_outlined,
    title: 'Room camera',
    how:
        "Open the Camera page. On the lab's Wi-Fi it is live; elsewhere it "
        'shows the latest photo and when it was taken.',
  ),
  (
    icon: Icons.health_and_safety_outlined,
    title: 'A sensor stops working',
    how:
        'In demo mode, pull out only the middle (data) wire of the '
        'temperature sensor. Home and Alerts show it at once, and within '
        'about 10 seconds Equipment health has a demo record. Push the wire '
        'back in: the board marks the record fixed by itself and keeps it.',
  ),
  (
    icon: Icons.event_available_outlined,
    title: 'Booking the lab',
    how:
        'On Schedule, choose a free time and book it. The board shows the '
        'booking on its screen.',
  ),
  (
    icon: Icons.document_scanner_outlined,
    title: 'Timetable from a photo (AI)',
    how:
        'On Schedule, tap the menu and Import from photo. Photograph a '
        'printed timetable straight on. Check each class it read, fix or '
        'remove any mistake, then Add.',
  ),
  (
    icon: Icons.edit_note,
    title: 'Alarm report written by AI',
    how:
        'After the smoke alarm above, press Room checked. Open it in Alerts '
        'and press Draft with AI: the app works out the times, AI only '
        'writes them up. Read it, change it, then save.',
  ),
  (
    icon: Icons.auto_awesome_outlined,
    title: "Today's note (AI)",
    how:
        'Open the app as staff for the first time in a day: Home shows a '
        'short note on yesterday and today, written once from the records '
        'and the same for everyone.',
  ),
];

class _GuideRow extends StatelessWidget {
  const _GuideRow({required this.step});

  final _Step step;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(step.icon, color: theme.colorScheme.primary, size: 26),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(step.title, style: theme.textTheme.titleSmall),
                const SizedBox(height: 2),
                Text(step.how, style: theme.textTheme.bodyMedium),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
