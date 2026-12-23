import 'package:flutter/material.dart';

import '../logic/free_times.dart';
import '../logic/lab_time.dart';
import '../state/lab_state.dart';
import '../widgets/action_feedback.dart';
import '../widgets/ui_kit.dart';

/// Books part of one free time.
class BookingSheet extends StatefulWidget {
  const BookingSheet({super.key, required this.day, required this.range});

  final DateTime day;
  final TimeRange range;

  @override
  State<BookingSheet> createState() => _BookingSheetState();
}

class _BookingSheetState extends State<BookingSheet> {
  final _purpose = TextEditingController();
  late int _start = startChoices(widget.range).first;
  late int _end = endChoices(widget.range, _start).take(2).last;
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _purpose.dispose();
    super.dispose();
  }

  Future<void> _book() async {
    final lab = LabScope.of(context);
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    final asks = lab.needsApproval(widget.day, _start, _end);
    final error = await lab.book(
      day: widget.day,
      start: _start,
      end: _end,
      purpose: _purpose.text,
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
    showMessage(
      messenger,
      asks
          ? 'Sent to an administrator. It is not booked until approved.'
          : 'Booked. Cooling starts before it; lights when someone comes in.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final ends = endChoices(widget.range, _start);
    final lab = LabScope.of(context);
    final asks = lab.needsApproval(widget.day, _start, _end);
    final limit = LabTime.hours(lab.settings.bookingLimitMinutes);
    final why = 'Over your $limit for that day, so';

    return SheetBody(
      title: 'Book ${LabTime.date(widget.day)}',
      children: [
        DropdownButtonFormField<int>(
          initialValue: _start,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'From'),
          items: [
            for (final m in startChoices(widget.range))
              DropdownMenuItem(value: m, child: Text(LabTime.hm(m))),
          ],
          onChanged: (value) => setState(() {
            _start = value ?? _start;
            if (!endChoices(widget.range, _start).contains(_end)) {
              _end = endChoices(widget.range, _start).first;
            }
          }),
        ),
        const SizedBox(height: 14),
        DropdownButtonFormField<int>(
          // Rebuilt when the start moves, since the choices change with it.
          key: ValueKey(_start),
          initialValue: _end,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'To'),
          items: [
            for (final m in ends)
              DropdownMenuItem(value: m, child: Text(LabTime.hm(m))),
          ],
          onChanged: (value) => setState(() => _end = value ?? _end),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _purpose,
          maxLength: 80,
          decoration: const InputDecoration(
            labelText: 'What for?',
            hintText: 'e.g. FYP testing',
          ),
        ),
        if (asks)
          Hint(
            '$why an administrator must approve it. The time is not held. If '
            'others ask too, whoever asked first goes first.',
          ),
        if (_error case final error?)
          Hint(error, color: Theme.of(context).colorScheme.error),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: _busy ? null : _book,
          child: Text(
            _busy
                ? 'Sending'
                : asks
                ? 'Ask for approval'
                : 'Book',
          ),
        ),
      ],
    );
  }
}
