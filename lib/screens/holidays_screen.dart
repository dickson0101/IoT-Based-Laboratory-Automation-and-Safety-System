import 'package:flutter/material.dart';

import '../logic/lab_time.dart';
import '../models/lab_records.dart';
import '../state/lab_state.dart';
import '../theme/app_theme.dart';
import '../widgets/action_feedback.dart';
import '../widgets/ui_kit.dart';
import 'holiday_import_screen.dart';

/// Public holidays and other days the lab is closed: no classes run (the
/// board starts no cooling) and nobody can book. Administrators manage
/// them; everybody sees them on Schedule.
class HolidaysScreen extends StatefulWidget {
  const HolidaysScreen({super.key});

  static Future<void> open(BuildContext context) => Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => const HolidaysScreen()));

  @override
  State<HolidaysScreen> createState() => _HolidaysScreenState();
}

class _HolidaysScreenState extends State<HolidaysScreen> {
  /// Ids ticked to delete together. Holding one down starts it.
  final _ticked = <String>{};
  bool _busy = false;

  void _tick(Holiday h) => setState(() {
    if (!_ticked.remove(h.id)) _ticked.add(h.id);
  });

  Future<void> _delete(LabState lab, List<Holiday> picked) async {
    final n = picked.length;
    final yes = await confirmAction(
      context,
      title: n == 1 ? 'Delete ${picked.first.name}?' : 'Delete $n closed days?',
      message:
          'The lab opens again on ${n == 1 ? picked.first.dates : 'those days'}.',
      action: 'Delete',
    );
    if (!yes || !mounted) return;
    setState(() => _busy = true);
    final ok = await runAction(
      context,
      lab.removeHolidays(picked),
      done: 'Deleted $n.',
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (ok) _ticked.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final lab = LabScope.of(context);
    final today = LabTime.key(LabTime.day(lab.labNow));
    final coming = [
      for (final h in lab.holidays)
        if (h.to.compareTo(today) >= 0) h,
    ];
    final past = [
      for (final h in lab.holidays.reversed)
        if (h.to.compareTo(today) < 0) h,
    ].take(10).toList();
    final shown = [...coming, ...past];
    final picked = [
      for (final h in shown)
        if (_ticked.contains(h.id)) h,
    ];
    final choosing = picked.isNotEmpty;

    Widget tile(Holiday h, {bool past = false}) => _HolidayTile(
      holiday: h,
      past: past,
      ticked: choosing ? _ticked.contains(h.id) : null,
      onTap: choosing && !_busy ? () => _tick(h) : null,
      onLongPress: lab.isAdmin && !_busy ? () => _tick(h) : null,
    );

    final page = Scaffold(
      appBar: choosing
          ? AppBar(
              leading: IconButton(
                onPressed: _busy ? null : () => setState(_ticked.clear),
                icon: const Icon(Icons.close),
                tooltip: 'Stop choosing',
              ),
              title: Text('${picked.length} chosen'),
              actions: [
                IconButton(
                  onPressed: _busy
                      ? null
                      : () => setState(
                          () => _ticked.addAll([for (final h in shown) h.id]),
                        ),
                  icon: const Icon(Icons.select_all),
                  tooltip: 'Choose all',
                ),
                IconButton(
                  onPressed: _busy ? null : () => _delete(lab, picked),
                  icon: const Icon(Icons.delete_outline),
                  tooltip: 'Delete chosen',
                ),
              ],
            )
          : AppBar(title: const Text('Holidays and closed days')),
      floatingActionButton: lab.isAdmin && !choosing
          ? FloatingActionButton.extended(
              onPressed: () => showAddClosedDays(
                context,
                byHand: () => showHolidayForm(context),
              ),
              icon: const Icon(Icons.add),
              label: const Text('Add closed days'),
            )
          : null,
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
          children: [
            const Hint(
              'On these days no classes run, the board starts no cooling, '
              'and the lab cannot be booked.',
            ),
            if (lab.isAdmin && shown.length > 1) ...[
              const SizedBox(height: 6),
              const Hint('Hold one down to choose several to delete.'),
            ],
            const SizedBox(height: 14),
            if (coming.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Text(
                  'No closed days coming.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppTheme.muted(context)),
                ),
              ),
            for (final h in coming) tile(h),
            if (past.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text('Past', style: AppTheme.label(context)),
              const SizedBox(height: 6),
              for (final h in past) tile(h, past: true),
            ],
          ],
        ),
      ),
    );
    // Back leaves the choosing first, then the page.
    return PopScope(
      canPop: !choosing,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && !_busy) setState(_ticked.clear);
      },
      child: page,
    );
  }
}

class _HolidayTile extends StatelessWidget {
  const _HolidayTile({
    required this.holiday,
    this.past = false,
    this.ticked,
    this.onTap,
    this.onLongPress,
  });

  final Holiday holiday;
  final bool past;

  /// Null while nothing is being chosen.
  final bool? ticked;
  final VoidCallback? onTap, onLongPress;

  @override
  Widget build(BuildContext context) {
    final lab = LabScope.of(context);
    final theme = Theme.of(context);
    final color = past ? AppTheme.muted(context) : const Color(0xFFB26A00);
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        onTap: onTap,
        onLongPress: onLongPress,
        selected: ticked ?? false,
        leading: switch (ticked) {
          null => Icon(Icons.event_busy, color: color, size: 30),
          true => Icon(
            Icons.check_circle,
            color: theme.colorScheme.primary,
            size: 30,
          ),
          false => Icon(
            Icons.circle_outlined,
            color: AppTheme.muted(context),
            size: 30,
          ),
        },
        title: Text(
          holiday.name,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
            color: past ? AppTheme.muted(context) : null,
          ),
        ),
        subtitle: Text(holiday.dates),
        trailing: lab.isAdmin && !past && ticked == null
            ? IconButton(
                onPressed: () => showHolidayForm(context, existing: holiday),
                icon: const Icon(Icons.edit_outlined),
                tooltip: 'Edit',
              )
            : null,
      ),
    );
  }
}

/// Add closed days, or change or delete some.
Future<void> showHolidayForm(BuildContext context, {Holiday? existing}) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _HolidayForm(existing: existing),
    );

class _HolidayForm extends StatefulWidget {
  const _HolidayForm({this.existing});

  final Holiday? existing;

  @override
  State<_HolidayForm> createState() => _HolidayFormState();
}

class _HolidayFormState extends State<_HolidayForm> {
  late final _name = TextEditingController(text: widget.existing?.name);
  late String? _from = widget.existing?.from;
  late String? _to = widget.existing?.to;
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _pick({required bool first}) async {
    final lab = LabScope.of(context);
    final today = LabTime.day(lab.labNow);
    final current = first ? _from : (_to ?? _from);
    final picked = await showDatePicker(
      context: context,
      initialDate: current == null
          ? DateTime(today.year, today.month, today.day)
          : DateTime.parse(current),
      firstDate: DateTime(today.year - 1),
      lastDate: DateTime(today.year + 3),
      helpText: first ? 'First closed day' : 'Last closed day',
    );
    if (picked == null) return;
    final key = LabTime.key(
      DateTime.utc(picked.year, picked.month, picked.day),
    );
    setState(() {
      if (first) {
        _from = key;
        if (_to == null || _to!.compareTo(key) < 0) _to = key;
      } else {
        _to = key;
      }
    });
  }

  Future<void> _save() async {
    final lab = LabScope.of(context);
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    final error = await lab.saveHoliday(
      Holiday(
        id: widget.existing?.id ?? lab.newHolidayId(),
        name: _name.text,
        from: _from ?? '',
        to: _to ?? _from ?? '',
      ),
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
    final booked = lab.bookingsOnClosedDays();
    showMessage(
      messenger,
      booked.isEmpty
          ? 'Saved. Those days are closed.'
          : 'Saved. ${booked.length} booking${booked.length == 1 ? ' is' : 's are'} '
                'on closed days: cancel them on Schedule.',
    );
  }

  Future<void> _delete() async {
    final lab = LabScope.of(context);
    final navigator = Navigator.of(context);
    final h = widget.existing!;
    final yes = await confirmAction(
      context,
      title: 'Delete ${h.name}?',
      message: 'The lab opens again on ${h.dates}.',
      action: 'Delete',
    );
    if (!yes || !mounted) return;
    final ok = await runAction(context, lab.removeHoliday(h), done: 'Deleted.');
    if (ok && mounted) navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final existing = widget.existing;
    return SheetBody(
      title: existing == null ? 'Add closed days' : 'Edit ${existing.name}',
      children: [
        TextField(
          controller: _name,
          maxLength: Holiday.maxName,
          decoration: const InputDecoration(
            labelText: 'Name',
            hintText: 'e.g. Deepavali, Semester break',
          ),
        ),
        const SizedBox(height: 6),
        DayButton('First day', _from, onPressed: () => _pick(first: true)),
        const SizedBox(height: 10),
        DayButton('Last day', _to, onPressed: () => _pick(first: false)),
        const SizedBox(height: 6),
        const Hint('For one day, pick the same day twice.'),
        if (_error case final error?)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Hint(error, color: Theme.of(context).colorScheme.error),
          ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: _busy ? null : _save,
          child: Text(_busy ? 'Saving' : 'Save'),
        ),
        if (existing != null) ...[
          const SizedBox(height: 8),
          TextButton.icon(
            onPressed: _busy ? null : _delete,
            icon: const Icon(Icons.delete_outline),
            label: const Text('Delete'),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
          ),
        ],
      ],
    );
  }
}
