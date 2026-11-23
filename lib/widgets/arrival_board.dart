import 'dart:async';

import 'package:flutter/material.dart';

import '../logic/lab_time.dart';
import '../state/lab_state.dart';
import '../theme/app_theme.dart';

/// The top of the Schedule tab, read like an MRT arrival board: what is on in
/// this room now, and what comes next and how long until it does.
class ArrivalBoard extends StatefulWidget {
  const ArrivalBoard({super.key});

  @override
  State<ArrivalBoard> createState() => _ArrivalBoardState();
}

class _ArrivalBoardState extends State<ArrivalBoard> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lab = LabScope.of(context);
    if (!lab.scheduleLoaded || !lab.bookingsLoaded) {
      return const SizedBox.shrink();
    }
    final now = lab.labNow;
    final today = LabTime.day(now);
    final minute = LabTime.minuteOf(now);

    RoomSession? current;
    // The next one from now, looking up to a week ahead.
    ({RoomSession session, int dayOffset})? next;
    for (var d = 0; d < 7 && next == null; d++) {
      for (final session in lab.sessionsOn(today.add(Duration(days: d)))) {
        if (d == 0 && session.start <= minute) {
          if (minute < session.end) current ??= session;
          continue;
        }
        next = (session: session, dayOffset: d);
        break;
      }
    }
    // Nothing to show: the day below already says so.
    if (current == null && next == null) return const SizedBox.shrink();

    String until(({RoomSession session, int dayOffset}) n) {
      if (n.dayOffset == 0) {
        final wait = n.session.start - minute;
        final h = wait ~/ 60;
        final m = wait % 60;
        if (h == 0) return 'in $m min';
        return m == 0 ? 'in $h h' : 'in $h h $m min';
      }
      if (n.dayOffset == 1) return 'tomorrow';
      return LabTime.weekdayShort[(today.weekday - 1 + n.dayOffset) % 7];
    }

    final rows = <Widget>[
      if (current != null)
        _Row(
          tag: 'NOW',
          subject: current.title,
          time: 'until ${LabTime.clock(current.end)}',
          detail: [
            if (current.who.isNotEmpty) current.who,
            current.isBooking ? 'booking' : 'class',
          ].join(' · '),
        ),
      if (next != null)
        _Row(
          tag: 'NEXT',
          subject: next.session.title,
          time: LabTime.clock(next.session.start),
          detail: [
            if (next.session.who.isNotEmpty) next.session.who,
            until(next),
          ].join(' · '),
        ),
    ];

    return Semantics(
      container: true,
      label: 'This room',
      child: Container(
        width: double.infinity,
        margin: const EdgeInsets.fromLTRB(16, 4, 16, 12),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
        decoration: BoxDecoration(
          color: AppTheme.boardNavy,
          borderRadius: BorderRadius.circular(AppTheme.radius),
        ),
        child: Column(
          children: [
            for (var i = 0; i < rows.length; i++) ...[
              if (i != 0) const Divider(height: 1, color: AppTheme.boardLine),
              rows[i],
            ],
          ],
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    required this.tag,
    required this.subject,
    required this.time,
    required this.detail,
  });

  final String tag;
  final String subject;
  final String time;
  final String detail;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: MediaQuery.textScalerOf(context).scale(56),
            child: Text(
              tag,
              style: const TextStyle(
                color: AppTheme.boardAmber,
                fontSize: 14,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.6,
                height: 1.6,
              ),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  spacing: 10,
                  children: [
                    Text(
                      subject,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        height: 1.3,
                      ),
                    ),
                    Text(
                      time,
                      style: const TextStyle(
                        color: AppTheme.boardAmber,
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  detail,
                  style: const TextStyle(
                    color: AppTheme.boardMuted,
                    fontSize: 14,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
