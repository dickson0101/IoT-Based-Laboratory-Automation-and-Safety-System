import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../data/camera_records.dart';
import '../data/groq_client.dart';
import '../data/reading_history.dart';
import '../logic/ai_reports.dart';
import '../logic/lab_time.dart';
import '../models/device_reading.dart';
import '../models/lab_records.dart';
import '../state/lab_state.dart';
import '../theme/app_theme.dart';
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
    final outcome = event.outcome;
    final over = event.closedAt != null;
    final (Color tone, IconData mark, String verdict) = switch (outcome) {
      CheckOutcome.real => (
        const Color(0xFFC62828),
        Icons.local_fire_department,
        'Real problem',
      ),
      CheckOutcome.falseAlarm => (
        const Color(0xFF1F9D55),
        Icons.verified_outlined,
        'No problem found',
      ),
      CheckOutcome.test => (
        const Color(0xFF1A6FB8),
        Icons.science_outlined,
        'Test',
      ),
      null => (
        over ? const Color(0xFF5B6B7C) : const Color(0xFFB26A00),
        over ? Icons.check_circle_outline : Icons.warning_amber_rounded,
        event.stage.label,
      ),
    };
    final handledAt = event.acknowledgedAt;
    final steps = <(String, String, String?)>[
      ('Began', at(event.occurredAt), null),
      if (handledAt != null)
        (
          'Handled',
          at(handledAt),
          [
            ?event.acknowledgedBy,
            if (event.responseTime case final wait?)
              'after ${LabTime.duration(wait)}',
          ].join(', '),
        ),
      if (event.raisedBy case final name?)
        // The board keeps who raised it, not when; and a raise can still
        // end as a test, so no claim about what was found.
        ('Raised to High', 'by $name', null),
      if (event.closedAt case final time?)
        (
          'Over',
          at(time),
          switch ([
            if (event.checkedBy case final name?) 'Closed by $name',
            if (event.checkedHow case final how?)
              how == 'person' ? 'someone went in' : 'checked on the camera',
          ]) {
            final parts when parts.isEmpty => null,
            final parts => parts.join(', '),
          },
        )
      else
        ('Now', event.stage.label, null),
    ];

    return Scaffold(
      appBar: AppBar(title: Text(event.title)),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
          children: [
            // What it turned out to be, at a glance.
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: tone.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(18),
              ),
              child: Row(
                children: [
                  Icon(mark, color: tone, size: 34),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          verdict,
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(
                                color: tone,
                                fontWeight: FontWeight.w800,
                              ),
                        ),
                        if (event.demo)
                          const Text('Demo: not counted in reports'),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            _AlarmPhoto(event: event),
            SectionCard(
              title: 'What happened',
              children: [
                for (final (i, (label, time, who)) in steps.indexed)
                  _Step(
                    label: label,
                    time: time,
                    detail: who,
                    color: tone,
                    last: i == steps.length - 1,
                  ),
              ],
            ),
            if (event.emailResult != null || event.whatsappResult != null) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (event.emailResult case final r?)
                    _Sent(
                      icon: Icons.mail_outline,
                      channel: 'Email',
                      ok: r == 'accepted',
                      why: event.emailWhy,
                    ),
                  if (event.whatsappResult case final r?)
                    _Sent(
                      icon: Icons.chat_outlined,
                      channel: 'WhatsApp',
                      ok: r == 'accepted',
                      why: event.whatsappWhy,
                    ),
                ],
              ),
            ],
            const SizedBox(height: 18),
            if (event.isLegacy)
              const Hint(
                'Saved before version 2.1. It cannot be changed and raises '
                'no alarm.',
              )
            else if (lab.canWriteAlarmReports)
              SectionCard(
                title: 'Report',
                children: [
                  const SizedBox(height: 4),
                  TextField(
                    controller: _report,
                    minLines: 3,
                    maxLines: 8,
                    maxLength: 1000,
                    onChanged: (_) {
                      if (_drafted) setState(() {});
                    },
                    decoration: InputDecoration(
                      hintText: 'What happened and what was done',
                      helperText: _drafted
                          ? 'Drafted by AI from the facts above. Check it, '
                                'change what is wrong, then save.'
                          : null,
                      helperMaxLines: 3,
                    ),
                  ),
                  // Stacked, so both fit with large text on a small phone.
                  // AI only once the room was checked: then every fact is in.
                  if (over && GroqClient.configured) ...[
                    OutlinedButton.icon(
                      onPressed: _drafting || _busy
                          ? null
                          : () => _draft(event),
                      icon: _drafting
                          ? const SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.auto_awesome_outlined),
                      label: Text(_drafting ? 'Writing…' : 'Draft with AI'),
                    ),
                    const SizedBox(height: 8),
                  ],
                  // Nothing written, nothing to save (the user's review,
                  // 2026-12-21: an empty report could be saved).
                  ValueListenableBuilder(
                    valueListenable: _report,
                    builder: (context, value, _) => FilledButton(
                      onPressed: _busy || value.text.trim().isEmpty
                          ? null
                          : () => _save(lab, event),
                      child: Text(_busy ? 'Saving' : 'Save report'),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

/// One step of the event on a line, with a dot and a rail between steps.
class _Step extends StatelessWidget {
  const _Step({
    required this.label,
    required this.time,
    required this.detail,
    required this.color,
    required this.last,
  });

  final String label, time;
  final String? detail;
  final Color color;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 22,
            child: Column(
              children: [
                const SizedBox(height: 6),
                Container(
                  width: 12,
                  height: 12,
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                  ),
                ),
                if (!last)
                  Expanded(
                    child: Container(
                      width: 2,
                      color: color.withValues(alpha: 0.3),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: last ? 4 : 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Under each other: a long time never squeezes the label.
                  Text(
                    label,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(time, style: theme.textTheme.bodyMedium),
                  if (detail case final d? when d.isNotEmpty)
                    Text(d, style: AppTheme.label(context)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// What a message service answered: Sent, or Not sent (tap for why).
class _Sent extends StatelessWidget {
  const _Sent({
    required this.icon,
    required this.channel,
    required this.ok,
    required this.why,
  });

  final IconData icon;
  final String channel;
  final bool ok;
  final String? why;

  @override
  Widget build(BuildContext context) {
    final color = ok ? const Color(0xFF1F9D55) : const Color(0xFFC62828);
    return ActionChip(
      avatar: Icon(ok ? Icons.check_circle : icon, size: 18, color: color),
      label: Text('$channel: ${ok ? 'sent' : 'not sent'}'),
      onPressed: ok
          ? null
          : () => showDialog<void>(
              context: context,
              builder: (dialogContext) => AlertDialog(
                title: Text('$channel not sent'),
                content: Text(
                  why ??
                      'The service gave no reason, or the board has no key '
                          'or address for it.',
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.of(dialogContext).pop(),
                    child: const Text('OK'),
                  ),
                ],
              ),
            ),
    );
  }
}

/// The readings nearest to when the alarm began: the alert keeps smoke and
/// temperature, the minute records add the rest.
class _Readings {
  const _Readings({
    this.tempC,
    this.humidity,
    this.smokeMv,
    this.someone,
  });

  final double? tempC, humidity;
  final int? smokeMv;
  final bool? someone;

  List<(IconData, String)> get chips => [
    if (tempC case final t?) (Icons.thermostat, '${t.toStringAsFixed(1)} °C'),
    if (humidity case final h?) (Icons.water_drop_outlined, '${h.round()}%'),
    if (smokeMv case final m?)
      (Icons.local_fire_department_outlined, 'gas $m mV'),
    if (someone case final s?)
      (
        s ? Icons.person : Icons.person_off_outlined,
        s ? 'someone in' : 'nobody in',
      ),
  ];
}

Future<_Readings> _readingsAt(AlertItem event) async {
  DeviceReading? nearest;
  try {
    final records = await loadReadings(
      since: event.occurredAt.subtract(const Duration(minutes: 2)),
      until: event.occurredAt.add(const Duration(minutes: 2)),
    );
    for (final r in records) {
      if (nearest == null ||
          r.recordedAt.difference(event.occurredAt).abs() <
              nearest.recordedAt.difference(event.occurredAt).abs()) {
        nearest = r;
      }
    }
  } catch (error) {
    debugPrint('Readings at the alarm not loaded: $error');
  }
  return _Readings(
    tempC: event.temperatureC ?? nearest?.temperatureC,
    humidity: nearest?.humidityPercent,
    smokeMv: event.smokeMilliVolts ?? nearest?.smokeMilliVolts,
    someone: nearest == null ? null : nearest.radarPresent || nearest.pirMotion,
  );
}

/// The photo the board took when the alarm began, with the readings of that
/// moment over it. Tap to see it full screen and pinch to zoom.
class _AlarmPhoto extends StatefulWidget {
  const _AlarmPhoto({required this.event});

  final AlertItem event;

  @override
  State<_AlarmPhoto> createState() => _AlarmPhotoState();
}

class _AlarmPhotoState extends State<_AlarmPhoto> {
  late final Future<KeptPhoto?> _photo = loadAlarmPhoto(widget.event.id);
  late final Future<_Readings> _readings = _readingsAt(widget.event);

  @override
  Widget build(BuildContext context) {
    final now = LabScope.of(context).now;
    return FutureBuilder<KeptPhoto?>(
      future: _photo,
      builder: (context, snap) {
        final photo = snap.data;
        return FutureBuilder<_Readings>(
          future: _readings,
          builder: (context, readingsSnap) {
            final chips = readingsSnap.data?.chips ?? const [];
            final taken = photo?.takenAt;
            final caption = taken == null
                ? 'At the start'
                : 'Photo ${LabTime.stamp(taken, now)}';
            if (photo == null) {
              // No photo: the readings alone.
              if (chips.isEmpty) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: _ReadingChips(chips: chips, dark: false),
              );
            }
            return Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: GestureDetector(
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    fullscreenDialog: true,
                    builder: (_) => _PhotoViewer(
                      bytes: photo.bytes,
                      caption: caption,
                      chips: chips,
                    ),
                  ),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: Stack(
                    children: [
                      AspectRatio(
                        aspectRatio: 4 / 3,
                        child: ColoredBox(
                          color: const Color(0xFF13171D),
                          child: Image.memory(
                            photo.bytes,
                            fit: BoxFit.cover,
                            gaplessPlayback: true,
                            semanticLabel: 'Photo taken when the alarm began',
                          ),
                        ),
                      ),
                      Positioned(
                        top: 10,
                        right: 10,
                        child: Container(
                          padding: const EdgeInsets.all(6),
                          decoration: const BoxDecoration(
                            color: Colors.black54,
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.zoom_out_map,
                            color: Colors.white,
                            size: 18,
                          ),
                        ),
                      ),
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: Container(
                          padding: const EdgeInsets.fromLTRB(10, 24, 10, 10),
                          decoration: const BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [Colors.transparent, Colors.black87],
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                caption,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 6),
                              _ReadingChips(chips: chips, dark: true),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _ReadingChips extends StatelessWidget {
  const _ReadingChips({required this.chips, required this.dark});

  final List<(IconData, String)> chips;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final fg = dark ? Colors.white : Theme.of(context).colorScheme.onSurface;
    final bg = dark
        ? Colors.white.withValues(alpha: 0.16)
        : AppTheme.raised(context);
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final (icon, text) in chips)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 15, color: fg),
                const SizedBox(width: 4),
                Text(
                  text,
                  style: TextStyle(
                    color: fg,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// The alarm photo on black, pinch to zoom, with the readings under it.
class _PhotoViewer extends StatelessWidget {
  const _PhotoViewer({
    required this.bytes,
    required this.caption,
    required this.chips,
  });

  final Uint8List bytes;
  final String caption;
  final List<(IconData, String)> chips;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(caption),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: InteractiveViewer(
                minScale: 1,
                maxScale: 6,
                child: Center(child: Image.memory(bytes, fit: BoxFit.contain)),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: _ReadingChips(chips: chips, dark: true),
            ),
            const Padding(
              padding: EdgeInsets.only(bottom: 10),
              child: Text(
                'Pinch to zoom',
                style: TextStyle(color: Colors.white60),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
