import 'package:flutter/material.dart';

import '../logic/lab_time.dart';
import '../models/booking.dart';
import '../models/lab_models.dart';
import '../state/lab_state.dart';
import '../widgets/action_feedback.dart';
import '../widgets/ui_kit.dart';

/// An administrator cancels somebody's booking, saying why.
class CancelBookingSheet extends StatefulWidget {
  const CancelBookingSheet({super.key, required this.booking});

  final Booking booking;

  @override
  State<CancelBookingSheet> createState() => _CancelBookingSheetState();
}

class _CancelBookingSheetState extends State<CancelBookingSheet> {
  final _reason = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _cancel() async {
    final lab = LabScope.of(context);
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    final error = await lab.cancelBooking(widget.booking, reason: _reason.text);
    if (!mounted) return;
    if (error != null) {
      setState(() {
        _busy = false;
        _error = error;
      });
      return;
    }
    navigator.pop();
    showMessage(messenger, 'Cancelled. Please tell them yourself.');
  }

  @override
  Widget build(BuildContext context) {
    final booking = widget.booking;

    return SheetBody(
      title: 'Cancel booking',
      children: [
        Hint(
          '"${booking.purpose}" by ${booking.byName}. They get the hours '
          'back and see your reason in the app. Nothing is sent to them, so '
          'tell them yourself.',
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _reason,
          maxLength: 80,
          decoration: const InputDecoration(
            labelText: 'Why?',
            hintText: 'e.g. Repairs',
          ),
        ),
        if (_error case final error?)
          Hint(error, color: Theme.of(context).colorScheme.error),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: _busy ? null : _cancel,
          child: Text(_busy ? 'Cancelling' : 'Cancel it'),
        ),
      ],
    );
  }
}

/// An administrator hands part or all of a booking to a lecturer who needs
/// the lab urgently.
class GiveBookingSheet extends StatefulWidget {
  const GiveBookingSheet({super.key, required this.booking});

  final Booking booking;

  @override
  State<GiveBookingSheet> createState() => _GiveBookingSheetState();
}

class _GiveBookingSheetState extends State<GiveBookingSheet> {
  final _reason = TextEditingController();
  LabUser? _lecturer;
  int? _start;
  late int _end = widget.booking.endMinute;
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _give(LabState lab) async {
    final lecturer = _lecturer;
    final start = _start;
    if (lecturer == null || start == null) {
      setState(() => _error = 'Choose a lecturer.');
      return;
    }
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    final error = await lab.giveBooking(
      widget.booking,
      to: lecturer,
      start: start,
      end: _end,
      reason: _reason.text,
    );
    if (!mounted) return;
    if (error != null) {
      setState(() {
        _busy = false;
        _error = error;
      });
      return;
    }
    navigator.pop();
    showMessage(messenger, 'Given. Please tell the student yourself.');
  }

  @override
  Widget build(BuildContext context) {
    final lab = LabScope.of(context);
    final booking = widget.booking;
    final starts = lab.giveStarts(booking);
    final lecturers = [
      for (final user in lab.teachingStaff)
        if (user.id != booking.byId) user,
    ];
    if (starts.isNotEmpty && !starts.contains(_start)) _start = starts.first;
    final start = _start;

    if (starts.isEmpty || start == null || lecturers.isEmpty) {
      return SheetBody(
        title: 'Give to a lecturer',
        children: [
          Hint(
            lecturers.isEmpty
                ? 'Nobody has the Lecturer role yet. Set it in Settings, '
                      'People.'
                : 'This booking is over.',
          ),
        ],
      );
    }
    final ends = [
      for (
        var m = start + Booking.slotMinutes;
        m <= booking.endMinute;
        m += Booking.slotMinutes
      )
        m,
    ];
    if (!ends.contains(_end)) _end = ends.last;

    return SheetBody(
      title: 'Give to a lecturer',
      children: [
        Hint(
          '"${booking.purpose}" by ${booking.byName}. They get those hours '
          'back and see your reason in the app. Nothing is sent to them, so '
          'tell them yourself.',
        ),
        const SizedBox(height: 16),
        DropdownButtonFormField<String>(
          initialValue: _lecturer?.id,
          isExpanded: true,
          hint: const Text('Choose a lecturer'),
          items: [
            for (final user in lecturers)
              DropdownMenuItem(
                value: user.id,
                child: Text(user.name, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (id) => setState(
            () => _lecturer = lecturers.firstWhere((user) => user.id == id),
          ),
        ),
        const SizedBox(height: 14),
        DropdownButtonFormField<int>(
          initialValue: start,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'From'),
          items: [
            for (final m in starts)
              DropdownMenuItem(value: m, child: Text(LabTime.clock(m))),
          ],
          onChanged: (m) => setState(() => _start = m ?? _start),
        ),
        const SizedBox(height: 14),
        DropdownButtonFormField<int>(
          // Rebuilt when the start moves, since the choices change with it.
          key: ValueKey(start),
          initialValue: _end,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'To'),
          items: [
            for (final m in ends)
              DropdownMenuItem(value: m, child: Text(LabTime.clock(m))),
          ],
          onChanged: (m) => setState(() => _end = m ?? _end),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _reason,
          maxLength: 80,
          decoration: const InputDecoration(
            labelText: 'Why?',
            hintText: 'e.g. Urgent replacement class',
          ),
        ),
        if (_error case final error?)
          Hint(error, color: Theme.of(context).colorScheme.error),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: _busy ? null : () => _give(lab),
          child: Text(_busy ? 'Saving' : 'Give it'),
        ),
      ],
    );
  }
}
