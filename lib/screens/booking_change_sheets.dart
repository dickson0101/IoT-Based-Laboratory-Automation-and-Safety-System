import 'package:flutter/material.dart';

import '../models/booking.dart';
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
    final notify = lab.canNotifyOwner(widget.booking);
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
    showMessage(
      messenger,
      notify
          ? 'Cancelled. The lab board will message them.'
          : 'Cancelled. They will see it in the app.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final booking = widget.booking;
    final notify = LabScope.of(context).canNotifyOwner(booking);

    return SheetBody(
      title: 'Cancel booking',
      children: [
        Hint(
          '"${booking.purpose}" by ${booking.byName}. They get the hours '
          'back and see your reason in the app'
          '${notify ? ', and by email and WhatsApp from the lab board' : ''}.',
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
