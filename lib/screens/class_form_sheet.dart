import 'package:flutter/material.dart';

import '../logic/lab_time.dart';
import '../logic/timetable_csv.dart';
import '../models/lab_models.dart';
import '../models/semester.dart';
import '../state/lab_state.dart';
import '../widgets/action_feedback.dart';

/// Adds or edits a class that repeats every week. Its day and times are
/// changed here too, so moving a class is just editing it. Pops with the day
/// (0 is Monday) and the class.
class ClassFormSheet extends StatefulWidget {
  const ClassFormSheet({
    super.key,
    required this.weekday,
    this.existing,
    this.semester,
  });

  /// 0 is Monday.
  final int weekday;
  final ScheduleEntry? existing;

  /// The semester the class is in, said at the top.
  final Semester? semester;

  @override
  State<ClassFormSheet> createState() => _ClassFormSheetState();
}

class _ClassFormSheetState extends State<ClassFormSheet> {
  late final _subject = TextEditingController(text: widget.existing?.subject);
  late final _code = TextEditingController(text: widget.existing?.code);
  late final _lecturer = TextEditingController(text: widget.existing?.lecturer);
  late int _day = widget.weekday;
  late int _start =
      TimetableCsv.minutesOf(widget.existing?.startTime ?? '') ?? 9 * 60;
  late int _end =
      TimetableCsv.minutesOf(widget.existing?.endTime ?? '') ?? 11 * 60;
  String? _error;
  late WeekPattern _weeks = widget.existing?.weeks ?? WeekPattern.every;

  @override
  void dispose() {
    _subject.dispose();
    _code.dispose();
    _lecturer.dispose();
    super.dispose();
  }

  /// Every half hour, plus a time from an imported file that is off it.
  List<int> _times(int current) =>
      {for (var m = 0; m < 24 * 60; m += 30) m, current}.toList()..sort();

  void _save() {
    final subject = _subject.text.trim();
    if (subject.isEmpty) {
      setState(() => _error = 'Enter a subject name.');
      return;
    }
    if (_end <= _start) {
      setState(() => _error = 'The class must end after it starts.');
      return;
    }
    final existing = widget.existing;
    final code = _code.text.trim().toUpperCase();
    Navigator.of(context).pop((
      _day,
      ScheduleEntry(
        id: existing?.id ?? 'sch-${DateTime.now().microsecondsSinceEpoch}',
        subject: subject,
        startTime: TimetableCsv.clock12(_start),
        endTime: TimetableCsv.clock12(_end),
        lecturer: _lecturer.text.trim(),
        room: LabScope.of(context).settings.title,
        group: existing?.group,
        enrolled: existing?.enrolled,
        code: code.isEmpty ? null : code,
        weeks: _weeks,
      ),
    ));
  }

  Widget _timeField(String label, int value, ValueChanged<int> onChanged) {
    return DropdownButtonFormField<int>(
      initialValue: value,
      isExpanded: true,
      decoration: InputDecoration(labelText: label),
      items: [
        for (final m in _times(value))
          DropdownMenuItem(value: m, child: Text(LabTime.hm(m))),
      ],
      onChanged: (picked) {
        if (picked != null) setState(() => onChanged(picked));
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.existing != null;
    final names = <String>{
      if (_lecturer.text.trim().isNotEmpty) _lecturer.text.trim(),
      for (final user in LabScope.of(context).teachingStaff) user.name,
    };

    final semester = widget.semester;
    return SheetBody(
      title: editing ? 'Edit class' : 'Add class',
      children: [
        if (semester != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(
              children: [
                Icon(
                  Icons.school_outlined,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Every week in ${semester.name}'
                    '${semester.dates.isEmpty ? '' : ' (${semester.dates})'}',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
              ],
            ),
          ),
        TextField(
          controller: _code,
          maxLength: 16,
          textCapitalization: TextCapitalization.characters,
          decoration: const InputDecoration(
            labelText: 'Course code (optional)',
            hintText: 'e.g. EEE3013',
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _subject,
          maxLength: 60,
          decoration: const InputDecoration(
            labelText: 'Subject',
            hintText: 'e.g. Software Engineering',
          ),
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<int>(
          initialValue: _day,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Day'),
          items: [
            for (var d = 0; d < 7; d++)
              DropdownMenuItem(value: d, child: Text(LabTime.weekdays[d])),
          ],
          onChanged: (d) => setState(() => _day = d ?? _day),
        ),
        const SizedBox(height: 14),
        _timeField('Start', _start, (m) => _start = m),
        const SizedBox(height: 14),
        _timeField('End', _end, (m) => _end = m),
        const SizedBox(height: 14),
        DropdownButtonFormField<WeekPattern>(
          initialValue: _weeks,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Weeks'),
          items: [
            for (final w in WeekPattern.values)
              DropdownMenuItem(value: w, child: Text(w.label)),
          ],
          onChanged: (w) => setState(() => _weeks = w ?? _weeks),
        ),
        const SizedBox(height: 14),
        if (names.isEmpty)
          TextField(
            controller: _lecturer,
            decoration: const InputDecoration(labelText: 'Lecturer (optional)'),
          )
        else
          DropdownButtonFormField<String>(
            initialValue: _lecturer.text.trim().isEmpty
                ? null
                : _lecturer.text.trim(),
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Lecturer (optional)'),
            items: [
              for (final name in names)
                DropdownMenuItem(
                  value: name,
                  child: Text(name, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (name) => _lecturer.text = name ?? '',
          ),
        if (_error case final error?) ...[
          const SizedBox(height: 10),
          Hint(error, color: Theme.of(context).colorScheme.error),
        ],
        const SizedBox(height: 20),
        FilledButton(
          onPressed: _save,
          child: Text(editing ? 'Save changes' : 'Add class'),
        ),
      ],
    );
  }
}
