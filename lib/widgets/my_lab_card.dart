import 'package:flutter/material.dart';

import '../logic/booking_policy.dart';
import '../logic/lab_time.dart';
import '../models/booking.dart';
import '../state/lab_state.dart';
import '../theme/app_theme.dart';
import '../widgets/ui_kit.dart';

/// For students and lecturers on Settings: their own bookings and where
/// they stand, and the lab's rules in a few lines.
class MyLabCard extends StatelessWidget {
  const MyLabCard({super.key});

  @override
  Widget build(BuildContext context) {
    final lab = LabScope.of(context);
    final me = lab.me;
    if (me == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final today = LabTime.day(lab.labNow);
    final todayKey = LabTime.key(today);

    final mine =
        [
          for (final b in lab.bookings)
            if (b.byId == me.id && b.date.compareTo(todayKey) >= 0) b,
        ]..sort((a, b) {
          final byDate = a.date.compareTo(b.date);
          return byDate != 0 ? byDate : a.startMinute.compareTo(b.startMinute);
        });
    final limit = lab.settings.bookingLimitMinutes;
    final used = lab.bookedMinutes(today, me.id);
    final noShows = [
      for (final r in lab.bookingRecords)
        if (r.booking.byId == me.id &&
            r.excusedBy == null &&
            lab.outcomeOf(r) == BookingOutcome.noShow &&
            today.difference(r.booking.day) <= BookingPolicy.noShowWindow)
          r,
    ].length;
    final until = lab.approvalNeededUntil(me.id);

    Widget stat(IconData icon, String value, String label, {Color? color}) =>
        Expanded(
          child: Column(
            children: [
              Icon(icon, color: color ?? theme.colorScheme.primary),
              const SizedBox(height: 4),
              Text(
                value,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: color,
                ),
              ),
              Text(
                label,
                textAlign: TextAlign.center,
                style: AppTheme.label(context),
              ),
            ],
          ),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 28),
        SectionCard(
          title: 'My lab',
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                stat(
                  Icons.event_available_outlined,
                  '${mine.length}',
                  'bookings coming',
                ),
                stat(
                  Icons.timelapse,
                  limit == 0
                      ? LabTime.hours(used)
                      : '${LabTime.hours(used)} / ${LabTime.hours(limit)}',
                  'booked today',
                ),
                stat(
                  Icons.event_busy_outlined,
                  '$noShows',
                  'no-shows, 30 days',
                  color: noShows > 0 ? const Color(0xFFB26A00) : null,
                ),
              ],
            ),
            if (until != null) ...[
              const SizedBox(height: 12),
              Text(
                'Your bookings need approval until '
                '${LabTime.date(LabTime.wall(until))}.',
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ],
          ],
        ),
        if (mine.isNotEmpty) ...[
          const SizedBox(height: 16),
          SectionCard(
            title: 'My bookings',
            children: ruledList(context, [
              for (final b in mine.take(6)) _BookingRow(booking: b),
            ]),
          ),
        ],
        const SizedBox(height: 16),
        SectionCard(
          title: 'Lab rules',
          children: ruledList(context, [
            _Rule(
              Icons.schedule,
              'Open ${LabTime.clock(lab.settings.openFromMinute)} to '
              '${LabTime.clock(lab.settings.openToMinute)}',
            ),
            _Rule(
              Icons.timelapse,
              limit == 0
                  ? 'No daily limit'
                  : 'Up to ${LabTime.hours(limit)} a day without approval',
            ),
            const _Rule(
              Icons.date_range,
              'Book up to ${BookingPolicy.daysAhead} days ahead',
            ),
            const _Rule(
              Icons.directions_run,
              'Not there after ${BookingPolicy.releaseAfterMinutes} min: '
              'others may book it',
            ),
          ]),
        ),
      ],
    );
  }
}

class _BookingRow extends StatelessWidget {
  const _BookingRow({required this.booking});

  final Booking booking;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: [
          Icon(Icons.event_note_outlined, color: theme.colorScheme.primary),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${LabTime.weekdayShort[booking.day.weekday - 1]} '
                  '${LabTime.date(booking.day)}, '
                  '${LabTime.clock(booking.startMinute)}-'
                  '${LabTime.clock(booking.endMinute)}',
                  style: theme.textTheme.titleSmall,
                ),
                Text(booking.purpose, style: AppTheme.label(context)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Rule extends StatelessWidget {
  const _Rule(this.icon, this.text);

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: [
          Icon(icon, size: 22, color: AppTheme.muted(context)),
          const SizedBox(width: 12),
          Expanded(
            child: Text(text, style: Theme.of(context).textTheme.bodyLarge),
          ),
        ],
      ),
    );
  }
}
