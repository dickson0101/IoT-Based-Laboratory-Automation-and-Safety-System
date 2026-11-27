import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import '../data/daily_insight_store.dart';
import '../data/groq_client.dart';
import '../logic/ai_reports.dart';
import '../logic/lab_time.dart';
import '../state/lab_state.dart';
import '../theme/app_theme.dart';

/// Today's note on Home (A3): yesterday in brief and what today holds.
///
/// The first staff member to open the app on a day writes it: the program
/// gathers the facts, AI puts them into a few sentences, and it is saved
/// once for everyone. Others just read it. Nothing shows until there is a
/// note, so Home never waits on it.
class DailyInsightCard extends StatefulWidget {
  const DailyInsightCard({super.key, this.preview});

  /// A fixed note, for tests and the layout preview.
  final String? preview;

  @override
  State<DailyInsightCard> createState() => _DailyInsightCardState();
}

class _DailyInsightCardState extends State<DailyInsightCard> {
  String? _text;
  bool _writing = false;

  /// The day already looked at, so each day is tried once per app run.
  String? _triedFor;

  @override
  Widget build(BuildContext context) {
    final lab = LabScope.of(context);
    final text = widget.preview ?? _text;
    if (widget.preview == null && Firebase.apps.isNotEmpty) {
      final day = LabTime.key(lab.labNow);
      // Facts need the timetable and bookings; wait for them.
      if (day != _triedFor && lab.scheduleLoaded && lab.bookingsLoaded) {
        _triedFor = day;
        WidgetsBinding.instance.addPostFrameCallback((_) => _fetch(lab, day));
      }
    }
    if (text == null && !_writing) return const SizedBox.shrink();
    return _Note(text: text);
  }

  Future<void> _fetch(LabState lab, String day) async {
    try {
      final saved = await loadInsight(day);
      if (saved != null) {
        if (mounted) setState(() => _text = saved.text);
        return;
      }
      final me = lab.me;
      if (!lab.isStaff || me == null || !GroqClient.configured) return;
      if (mounted) setState(() => _writing = true);

      final today = LabTime.day(lab.labNow);
      final yesterday = today.subtract(const Duration(days: 1));
      int? recorded;
      try {
        recorded = await countReadings(
          LabTime.moment(LabTime.key(yesterday), 0),
          LabTime.moment(day, 0),
        );
      } catch (error) {
        debugPrint('Readings not counted: $error');
      }
      final facts = AiReports.dayFacts(
        today: today,
        schedule: lab.schedule,
        bookings: lab.bookings,
        bookingRecords: lab.bookingRecords,
        attendance: lab.attendance,
        alerts: lab.alerts,
        health: lab.health,
        minutesRecordedYesterday: recorded,
      );
      final answer = await GroqClient().askForJson(AiReports.dayPrompt(facts));
      final note = await saveInsightOnce(
        day,
        AiReports.dayInsight(answer),
        byId: me.id,
        model: GroqClient.model,
      );
      if (mounted) setState(() => _text = note.text);
    } catch (error) {
      // A nice-to-have: Home carries on without it.
      debugPrint("Today's note not written: $error");
    } finally {
      if (mounted && _writing) setState(() => _writing = false);
    }
  }
}

class _Note extends StatelessWidget {
  const _Note({required this.text});

  /// Null while it is being written.
  final String? text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final text = this.text;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Material(
        color: scheme.primaryContainer.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(AppTheme.radius),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.auto_awesome, size: 20, color: scheme.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      "Today's note",
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Text(
                    'Written by AI',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: AppTheme.muted(context),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (text == null)
                Row(
                  children: [
                    const SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        "Writing today's note…",
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: AppTheme.muted(context),
                        ),
                      ),
                    ),
                  ],
                )
              else
                Text(text, style: theme.textTheme.bodyLarge),
            ],
          ),
        ),
      ),
    );
  }
}
