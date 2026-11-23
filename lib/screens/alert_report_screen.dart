import 'package:flutter/material.dart';

import '../logic/lab_time.dart';
import '../models/lab_records.dart';
import '../state/lab_state.dart';
import '../widgets/action_feedback.dart';
import '../widgets/ui_kit.dart';

/// One event: the times as recorded, worked out by the program, and a
/// summary that staff can write. Nothing here is sent or claimed as sent.
class AlertReportScreen extends StatefulWidget {
  const AlertReportScreen({super.key, required this.alertId});

  final String alertId;

  @override
  State<AlertReportScreen> createState() => _AlertReportScreenState();
}

class _AlertReportScreenState extends State<AlertReportScreen> {
  final _report = TextEditingController();
  bool _filled = false;
  bool _busy = false;

  @override
  void dispose() {
    _report.dispose();
    super.dispose();
  }

  Future<void> _save(LabState lab, AlertItem alert) async {
    setState(() => _busy = true);
    await runAction(
      context,
      lab.saveReport(alert, _report.text),
      done: 'Report saved.',
    );
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final lab = LabScope.of(context);
    AlertItem? alert;
    for (final item in lab.alerts) {
      if (item.id == widget.alertId) alert = item;
    }
    if (alert == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Event')),
        body: const EmptyState(
          icon: Icons.history,
          title: 'Not found',
          message: 'This event is no longer in the list.',
        ),
      );
    }
    final event = alert;
    if (!_filled) {
      _filled = true;
      _report.text = event.report ?? '';
    }

    String at(DateTime time) => LabTime.stamp(time, lab.now);
    final received = event.receivedAt;
    final rows = <(String, String)>[
      ('Began', at(event.occurredAt)),
      if (received != null &&
          received.difference(event.occurredAt) > const Duration(minutes: 1))
        ('Reached the cloud', at(received)),
      ('Now', event.stage.label),
      if (event.smokeMilliVolts case final mv?)
        ('Smoke at the start', '$mv mV'),
      if (event.temperatureC case final temp?)
        ('Temperature at the start', '${temp.toStringAsFixed(1)} °C'),
      if (event.confirmedAt case final time?) ('Confirmed', at(time)),
      if (event.acknowledgedBy case final name?) ('Handled by', name),
      if (event.responseTime case final wait?)
        ('Response time', LabTime.duration(wait)),
      if (event.clearedAt case final time?) ('Readings recovered', at(time)),
      if (event.closedAt case final time?) ('Closed', at(time)),
      if (event.checkedBy case final name?) ('Room checked by', name),
      if (event.outcome case final outcome?) ('It was', outcome.label),
      if (event.demo) ('Demo', 'Not counted'),
    ];

    return Scaffold(
      appBar: AppBar(title: Text(event.title)),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
          children: [
            SectionCard(
              children: ruledList(context, [
                for (final (label, value) in rows)
                  DataRow2(label: label, value: value),
              ]),
            ),
            const SizedBox(height: 16),
            if (event.isLegacy)
              const Hint(
                'Saved before version 2.1. It cannot be changed and raises '
                'no alarm.',
              )
            else if (lab.isStaff) ...[
              TextField(
                controller: _report,
                minLines: 3,
                maxLines: 8,
                maxLength: 1000,
                decoration: const InputDecoration(
                  labelText: 'What happened and what was done',
                  alignLabelWithHint: true,
                ),
              ),
              FilledButton(
                onPressed: _busy ? null : () => _save(lab, event),
                child: Text(_busy ? 'Saving' : 'Save report'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
