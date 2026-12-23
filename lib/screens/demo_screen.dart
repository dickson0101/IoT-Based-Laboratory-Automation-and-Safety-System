import 'package:flutter/material.dart';

import '../logic/lab_time.dart';
import '../logic/timetable_csv.dart';
import '../state/lab_state.dart';
import '../widgets/action_feedback.dart';

/// Demo mode, for showing automation without waiting 15 minutes, and a High
/// gas alarm after 5 seconds instead of 30. The board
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
    // Today's first class: just before it (cooling starts early), and as it
    // begins (nobody there: cooling off after 5 seconds).
    final today = LabTime.day(lab.labNow);
    ({int start, String name})? first;
    for (final e in lab.classesOn(today)) {
      final start = TimetableCsv.minutesOf(e.startTime);
      if (start == null || lab.cancelReason(today, e) != null) continue;
      if (first == null || start < first.start) {
        first = (start: start, name: e.shortName);
      }
    }
    final prep = lab.settings.preparationMinutes;
    final choices = <int, String>{
      -1: 'The real time',
      if (first case final f?) ...{
        if (f.start - prep >= 0)
          f.start - prep:
              '${LabTime.clock(f.start - prep)}, just before ${f.name}',
        f.start: '${LabTime.clock(f.start)}, ${f.name} begins',
      },
      closing: '${LabTime.clock(closing)}, closing time',
    };

    return Scaffold(
      appBar: AppBar(title: const Text('Demo mode')),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: [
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
              'Functions to show',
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
typedef _Step = ({IconData icon, String title});

const List<_Step> _guide = [
  (icon: Icons.local_fire_department_outlined, title: 'Gas alarm'),
  (icon: Icons.lightbulb_outline, title: 'Lights follow people'),
  (icon: Icons.ac_unit, title: 'Cooling before a class'),
  (icon: Icons.touch_app_outlined, title: 'Control from the phone'),
  (icon: Icons.videocam_outlined, title: 'Room camera'),
  (icon: Icons.health_and_safety_outlined, title: 'A sensor stops working'),
  (icon: Icons.event_available_outlined, title: 'Booking the lab'),
  (icon: Icons.document_scanner_outlined, title: 'Timetable from a photo (AI)'),
  (icon: Icons.edit_note, title: 'Alarm report written by AI'),
  (icon: Icons.auto_awesome_outlined, title: "Today's note (AI)"),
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
              children: [Text(step.title, style: theme.textTheme.titleSmall)],
            ),
          ),
        ],
      ),
    );
  }
}
