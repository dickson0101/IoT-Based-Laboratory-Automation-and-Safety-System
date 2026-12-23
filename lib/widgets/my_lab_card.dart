import 'package:flutter/material.dart';

import '../logic/lab_time.dart';
import '../state/lab_state.dart';
import '../theme/app_theme.dart';
import '../widgets/ui_kit.dart';

/// For students and staff on Settings: their one booking (one at a time),
/// or that they have none. Nothing else to read.
class MyLabCard extends StatelessWidget {
  const MyLabCard({super.key});

  @override
  Widget build(BuildContext context) {
    final lab = LabScope.of(context);
    final me = lab.me;
    if (me == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final booking = lab.openBookingOf(me.id);
    final waiting =
        booking != null &&
        !lab.bookings.any((b) => b.id == booking.id && b.byId == me.id);
    final tint = waiting ? const Color(0xFFB26A00) : theme.colorScheme.primary;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 28),
        SectionCard(
          title: 'My booking',
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Row(
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: tint.withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      booking == null
                          ? Icons.event_available_outlined
                          : waiting
                          ? Icons.hourglass_empty
                          : Icons.event_note_outlined,
                      color: tint,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: booking == null
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'No booking',
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              Text(
                                'Book a free time on Schedule.',
                                style: AppTheme.label(context),
                              ),
                            ],
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${LabTime.weekdayShort[booking.day.weekday - 1]} '
                                '${LabTime.date(booking.day)}, '
                                '${LabTime.clock(booking.startMinute)} to '
                                '${LabTime.clock(booking.endMinute)}',
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              Text(
                                booking.purpose,
                                style: AppTheme.label(context),
                              ),
                              if (waiting)
                                Text(
                                  'Waiting for an administrator',
                                  style: TextStyle(
                                    color: tint,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                            ],
                          ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }
}
