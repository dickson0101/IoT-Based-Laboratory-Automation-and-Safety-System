import 'package:flutter/material.dart';

import '../logic/lab_time.dart';
import '../models/booking.dart';
import '../models/lab_models.dart';
import '../state/lab_state.dart';
import '../widgets/action_feedback.dart';
import '../widgets/status_pill.dart';
import '../widgets/ui_kit.dart';

/// Where an administrator decides the bookings that are over the daily limit.
class BookingRequestsScreen extends StatelessWidget {
  const BookingRequestsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final lab = LabScope.of(context);
    final waiting = lab.waitingRequests;
    final limit = lab.settings.bookingLimitMinutes;

    return Scaffold(
      appBar: AppBar(title: const Text('Booking requests')),
      body: SafeArea(
        top: false,
        child: waiting.isEmpty
            ? EmptyState(
                icon: Icons.event_available_outlined,
                title: 'Nothing to approve',
                message: limit == 0
                    ? 'There is no daily limit, so every booking is approved '
                          'at once.'
                    : 'Bookings over ${LabTime.hours(limit)} a day for one '
                          'person wait here.',
              )
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                children: [
                  const Hint(
                    'Listed in the order they asked. For the same time, the '
                    'one who asked first goes first. Approving it takes the '
                    'others for that time off this list.',
                  ),
                  const SizedBox(height: 12),
                  for (final request in waiting)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _RequestCard(
                        key: ValueKey(request.booking.id),
                        request: request,
                      ),
                    ),
                ],
              ),
      ),
    );
  }
}

class _RequestCard extends StatefulWidget {
  const _RequestCard({super.key, required this.request});

  final BookingRequest request;

  @override
  State<_RequestCard> createState() => _RequestCardState();
}

class _RequestCardState extends State<_RequestCard> {
  bool _busy = false;

  Future<void> _run(Future<String?> Function() save, String done) async {
    setState(() => _busy = true);
    await runAction(context, save(), done: done);
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _decline(LabState lab) async {
    final booking = widget.request.booking;
    final yes = await confirmAction(
      context,
      title: 'Decline this request?',
      message: '"${booking.purpose}" by ${booking.byName} will not be booked.',
      action: 'Decline',
    );
    if (!yes || !mounted) return;
    await _run(() => lab.declineBooking(widget.request), 'Declined.');
  }

  @override
  Widget build(BuildContext context) {
    final lab = LabScope.of(context);
    final booking = widget.request.booking;
    final day = booking.day;
    final position = lab.linePosition(widget.request);
    final behind = lab.waitingBehind(widget.request);
    final first = position == 1;
    final asked = widget.request.requestedAt;
    final place = !first
        ? 'Number $position in line'
        : behind > 0
        ? 'First in line, $behind waiting behind'
        : null;
    final already = lab.bookedMinutes(day, booking.byId);
    final length = booking.endMinute - booking.startMinute;

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (place != null) ...[
              StatusPill(
                level: first ? StatusLevel.normal : StatusLevel.offline,
                text: place,
              ),
              const SizedBox(height: 8),
            ],
            Text(
              booking.purpose,
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 2),
            Hint(booking.byName),
            if (asked != null) Hint('Asked ${LabTime.stamp(asked, lab.now)}'),
            Text(
              '${LabTime.weekdayShort[day.weekday - 1]} ${LabTime.date(day)}, '
              '${LabTime.clock(booking.startMinute)} to '
              '${LabTime.clock(booking.endMinute)}',
            ),
            Hint(
              'Asking for ${LabTime.hours(length)}. Already has '
              '${already == 0 ? 'none' : LabTime.hours(already)} that day.',
            ),
            if (lab.approvalNeededUntil(booking.byId) != null)
              Hint(
                'Had 3 no-shows in 30 days, so every booking is asked.',
                color: StatusLevel.warning.color(context),
              ),
            Wrap(
              spacing: 8,
              children: [
                // Nobody has to choose: only the first in line has it.
                if (first)
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () => _run(
                            () => lab.approveBooking(widget.request),
                            'Approved and booked.',
                          ),
                    child: const Text('Approve'),
                  ),
                TextButton(
                  onPressed: _busy ? null : () => _decline(lab),
                  style: TextButton.styleFrom(
                    foregroundColor: Theme.of(context).colorScheme.error,
                  ),
                  child: const Text('Decline'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
