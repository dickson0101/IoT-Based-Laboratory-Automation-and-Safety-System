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
  const DailyInsightCard({
    super.key,
    this.preview,
    this.previewStats = const {},
  });

  /// A fixed note, for tests and the layout preview.
  final String? preview;
  final Map<String, int> previewStats;

  @override
  State<DailyInsightCard> createState() => _DailyInsightCardState();
}

class _DailyInsightCardState extends State<DailyInsightCard> {
  String? _text;
  Map<String, int> _stats = const {};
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
    return _Note(
      text: text,
      stats: widget.preview != null ? widget.previewStats : _stats,
    );
  }

  Future<void> _fetch(LabState lab, String day) async {
    try {
      final saved = await loadInsight(day);
      if (saved != null) {
        if (mounted) {
          setState(() {
            _text = saved.text;
            _stats = saved.stats;
          });
        }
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
      if (mounted) {
        setState(() {
          _text = note.text;
          _stats = note.stats;
        });
      }
    } catch (error) {
      // A nice-to-have: Home carries on without it.
      debugPrint("Today's note not written: $error");
    } finally {
      if (mounted && _writing) setState(() => _writing = false);
    }
  }
}

class _Note extends StatelessWidget {
  const _Note({required this.text, required this.stats});

  /// Null while it is being written.
  final String? text;
  final Map<String, int> stats;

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
              if (stats.isNotEmpty) ...[
                const SizedBox(height: 12),
                _Tiles(stats: stats),
              ],
              const SizedBox(height: 10),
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
