import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/daily_insight_store.dart';
import '../data/groq_client.dart';
import '../logic/ai_reports.dart';
import '../logic/lab_time.dart';
import '../state/lab_state.dart';
import '../theme/app_theme.dart';

/// Today's note (A3): yesterday in brief and what today holds, as a short
/// pop-up the first time the app is opened on a day on this phone. It takes
/// no room on Home; History keeps every note.
///
/// The first staff member to open the app on a day writes it: the program
/// gathers the facts, AI puts them into a sentence or two, and it is saved
/// once for everyone.
class DailyInsightCard extends StatefulWidget {
  const DailyInsightCard({super.key});

  @override
  State<DailyInsightCard> createState() => _DailyInsightCardState();
}

/// The note in a dialog: the numbers as tiles, then the words.
Future<void> showDailyNote(BuildContext context, DailyInsight note) {
  final title = note.day.isEmpty
      ? "Today's note"
      : LabTime.date(DateTime.parse('${note.day}T00:00:00Z'));
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      icon: const Icon(Icons.auto_awesome),
      title: Text(title),
      scrollable: true,
      content: DailyNoteView(text: note.text, stats: note.stats),
      actions: [
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('OK'),
        ),
      ],
    ),
  );
}

/// The tiles and the words, as the pop-up and History show them.
class DailyNoteView extends StatelessWidget {
  const DailyNoteView({super.key, required this.text, required this.stats});

  final String text;
  final Map<String, int> stats;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (stats.isNotEmpty) ...[
          _Tiles(stats: stats),
          const SizedBox(height: 14),
        ],
        Text(text, style: Theme.of(context).textTheme.bodyLarge),
        const SizedBox(height: 8),
        Text('Written by AI', style: AppTheme.label(context)),
      ],
    );
  }
}

class _DailyInsightCardState extends State<DailyInsightCard> {
  static const _shownKey = 'daily_note_shown';

  /// The day already looked at, so each day is tried once per app run.
  String? _triedFor;

  @override
  Widget build(BuildContext context) {
    final lab = LabScope.of(context);
    if (Firebase.apps.isNotEmpty) {
      final day = LabTime.key(lab.labNow);
      // Facts need the timetable and bookings; wait for them.
      if (day != _triedFor && lab.scheduleLoaded && lab.bookingsLoaded) {
        _triedFor = day;
        WidgetsBinding.instance.addPostFrameCallback((_) => _fetch(lab, day));
      }
    }
    return const SizedBox.shrink();
  }

  /// Once a day on this phone.
  Future<void> _show(DailyInsight note, String day) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getString(_shownKey) == day) return;
      await prefs.setString(_shownKey, day);
    } catch (_) {
      // Without storage it may show again next time; that is all.
    }
    if (!mounted) return;
    await showDailyNote(context, note);
  }

  Future<void> _fetch(LabState lab, String day) async {
    try {
      final saved = await loadInsight(day);
      if (saved != null) {
        await _show(saved, day);
        return;
      }
      final me = lab.me;
      if (!lab.isStaff || me == null || !GroqClient.configured) return;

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
      final stats = AiReports.dayStats(
        today: today,
        schedule: {
          for (var d = 0; d < 7; d++)
            d: lab.classesOn(today.add(Duration(days: d - today.weekday + 1))),
        },
        bookings: lab.bookings,
        attendance: lab.attendance,
        alerts: lab.alerts,
        health: lab.health,
        minutesRecordedYesterday: recorded,
      );
      final answer = await GroqClient().askForJson(AiReports.dayPrompt(facts));
      final note = await saveInsightOnce(
        day,
        AiReports.dayInsight(answer),
        stats: stats,
        byId: me.id,
        model: GroqClient.model,
      );
      await _show(note, day);
    } catch (error) {
      // A nice-to-have: Home carries on without it.
      debugPrint("Today's note not written: $error");
    }
  }
}

/// The day in pictures: one tile per number, coloured when it needs a look.
class _Tiles extends StatelessWidget {
  const _Tiles({required this.stats});

  final Map<String, int> stats;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    const warn = Color(0xFFB3261E);
    final online = stats['minutesOnlineYesterday'];
    final tiles = <(IconData, String, String, Color)>[
      (
        Icons.school_outlined,
        '${stats['classesToday'] ?? 0}',
        'classes today',
        scheme.primary,
      ),
      (
        Icons.event_available_outlined,
        '${stats['bookingsToday'] ?? 0}',
        'bookings today',
        const Color(0xFF00796B),
      ),
      (
        Icons.local_fire_department_outlined,
        '${stats['alarmsYesterday'] ?? 0}',
        'alarms yesterday',
        (stats['alarmsYesterday'] ?? 0) > 0 ? warn : AppTheme.muted(context),
      ),
      (
        Icons.event_busy_outlined,
        '${stats['noShowsYesterday'] ?? 0}',
        'no-shows yesterday',
        (stats['noShowsYesterday'] ?? 0) > 0
            ? const Color(0xFFB26A00)
            : AppTheme.muted(context),
      ),
      (
        Icons.build_outlined,
        '${stats['openProblems'] ?? 0}',
        'problems open',
        (stats['openProblems'] ?? 0) > 0
            ? const Color(0xFFB26A00)
            : AppTheme.muted(context),
      ),
      if (online != null)
        (
          Icons.wifi,
          '${(online * 100 / 1440).round()}%',
          'board online yesterday',
          const Color(0xFF1565C0),
        ),
    ];
    return LayoutBuilder(
      builder: (context, c) {
        final perRow = c.maxWidth >= 420 ? 3 : 2;
        final width = (c.maxWidth - (perRow - 1) * 8) / perRow;
        return Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (icon, value, label, color) in tiles)
              Container(
                width: width,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surface,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.14),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(icon, size: 19, color: color),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            value,
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            label,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: AppTheme.label(context)
                                .copyWith(fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}
