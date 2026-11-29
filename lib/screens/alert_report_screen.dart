import 'package:flutter/material.dart';

import '../data/groq_client.dart';
import '../data/reading_history.dart';
import '../logic/ai_reports.dart';
import '../logic/lab_time.dart';
import '../models/lab_records.dart';
import '../state/lab_state.dart';
import '../widgets/action_feedback.dart';
import '../widgets/ui_kit.dart';

/// One event: the times as recorded, worked out by the program, and a
/// summary that staff can write, or have AI draft from those facts (A2).
/// Nothing here is sent or claimed as sent.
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
  bool _drafting = false;

  /// Shown under the box once AI has written in it.
  bool _drafted = false;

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

  /// Asks AI to write the summary from the recorded facts; the person then
  /// reads it, changes what they want and saves.
  Future<void> _draft(AlertItem alert) async {
    final messenger = ScaffoldMessenger.of(context);
    if (_report.text.trim().isNotEmpty) {
      final replace = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Replace what is written?'),
          content: const Text(
            'The AI draft takes the place of the text in the box. Nothing '
            'is saved until you press Save report.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Keep mine'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Replace'),
            ),
          ],
        ),
      );
      if (replace != true || !mounted) return;
    }
    setState(() => _drafting = true);
    try {
      // The highest readings while it lasted; at most three hours of
      // records, and the draft is written without them if they fail.
      int? peakMv;
      double? peakC;
      try {
        final end = alert.closedAt ?? alert.clearedAt;
        final readings = await loadReadings(
          since: alert.occurredAt,
          until: end == null || end.difference(alert.occurredAt).inHours > 3
              ? alert.occurredAt.add(const Duration(hours: 3))
              : end.add(const Duration(minutes: 1)),
        );
        for (final r in readings) {
          if (peakMv == null || r.smokeMilliVolts > peakMv) {
            peakMv = r.smokeMilliVolts;
          }
          if (r.temperatureC case final c?) {
            if (peakC == null || c > peakC) peakC = c;
          }
        }
      } catch (error) {
        debugPrint('Readings for the report not loaded: $error');
      }
      final facts = AiReports.eventFacts(
        alert,
        peakSmokeMv: peakMv,
        peakTempC: peakC,
      );
      final answer = await GroqClient().askForJson(
        AiReports.eventPrompt(facts),
      );
      final draft = AiReports.eventDraft(answer);
      if (!mounted) return;
      setState(() {
        _report.text = draft.length > 1000 ? draft.substring(0, 1000) : draft;
        _drafted = true;
      });
    } on GroqException catch (error) {
      showMessage(messenger, error.message);
    } on FormatException {
      showMessage(messenger, 'The AI answer could not be read. Try again.');
    } finally {
      if (mounted) setState(() => _drafting = false);
    }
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
      // Only what the services answered the board: never "delivered".
      if (event.emailResult case final r?)
        (
          'Email',
          r == 'accepted' ? 'Accepted by EmailJS' : 'Failed after 3 tries',
        ),
      if (event.whatsappResult case final r?)
        (
          'WhatsApp',
          r == 'accepted' ? 'Accepted by UltraMsg' : 'Failed after 3 tries',
        ),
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
              // Only once the room was checked: then every fact is in.
              if (event.closedAt != null && GroqClient.configured) ...[
                OutlinedButton.icon(
                  onPressed: _drafting || _busy ? null : () => _draft(event),
                  icon: _drafting
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.auto_awesome_outlined),
                  label: Text(_drafting ? 'Writing…' : 'Draft with AI'),
                ),
                const SizedBox(height: 12),
              ],
              TextField(
                controller: _report,
                minLines: 3,
                maxLines: 8,
                maxLength: 1000,
                onChanged: (_) {
                  if (_drafted) setState(() {});
                },
                decoration: InputDecoration(
                  labelText: 'What happened and what was done',
                  alignLabelWithHint: true,
                  helperText: _drafted
                      ? 'Drafted by AI from the facts above. Check it, change '
                            'what is wrong, then save.'
                      : null,
                  helperMaxLines: 3,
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
