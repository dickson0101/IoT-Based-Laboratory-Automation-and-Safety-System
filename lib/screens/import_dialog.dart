import 'package:flutter/material.dart';

import '../logic/lab_time.dart';
import '../logic/timetable_csv.dart';
import '../models/semester.dart';
import '../state/lab_state.dart';
import '../theme/app_theme.dart';
import 'semesters_screen.dart';

/// What an import found, the semester it goes into (any of them, or a new
/// one made here), and Replace or Add. Pops ("replace" or "add", semester).
class ImportDialog extends StatefulWidget {
  const ImportDialog({
    super.key,
    required this.result,
    required this.what,
    this.initial,
  });

  final TimetableImport result;

  /// "file" or "photo".
  final String what;
  final Semester? initial;

  @override
  State<ImportDialog> createState() => _ImportDialogState();
}

class _ImportDialogState extends State<ImportDialog> {
  late String? _id = widget.initial?.id;

  Future<void> _newSemester(LabState lab) async {
    final before = {for (final s in lab.semesters) s.id};
    await showSemesterForm(context);
    if (!mounted) return;
    for (final s in lab.semesters) {
      if (!before.contains(s.id)) setState(() => _id = s.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final lab = LabScope.of(context);
    final result = widget.result;
    final dayCount = result.schedule.keys.length;
    final semesters = [
      for (final s in lab.semesters)
        if (s.from != null) s,
    ];
    Semester? chosen;
    for (final s in semesters) {
      if (s.id == _id) chosen = s;
    }
    final today = LabTime.key(LabTime.day(lab.labNow));

    return AlertDialog(
      title: Text(
        result.count == 0
            ? 'No classes found'
            : '${result.count} classes on $dayCount '
                  'day${dayCount == 1 ? '' : 's'}',
      ),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (result.count > 0) ...[
            const Text('Which semester are these classes for?'),
            const SizedBox(height: 8),
            if (semesters.isEmpty)
              const Text('There is no semester yet. Add one first.')
            else
              DropdownButtonFormField<String>(
                initialValue: chosen?.id,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Semester'),
                items: [
                  for (final s in semesters.reversed)
                    DropdownMenuItem(
                      value: s.id,
                      child: Text(
                        '${s.name}'
                        '${s.covers(today) ? ' (now)' : ''}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (id) => setState(() => _id = id),
              ),
            if (chosen != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  '${chosen.dates}. It has ${chosen.classCount} '
                  'class${chosen.classCount == 1 ? '' : 'es'} now.',
                  style: AppTheme.label(context),
                ),
              ),
            if (lab.isAdmin)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => _newSemester(lab),
                  icon: const Icon(Icons.add),
                  label: const Text('New semester'),
                ),
              ),
            const SizedBox(height: 8),
            Text(
              chosen == null
                  ? 'Pick the semester, then replace its classes with this '
                        '${widget.what} or add these to them.'
                  : 'Replace the classes of ${chosen.name} with this '
                        '${widget.what}, or add these to them? Other '
                        'semesters stay as they are.',
            ),
          ],
          if (result.problems.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              '${result.problems.length} '
              'row${result.problems.length == 1 ? '' : 's'} skipped:',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            for (final problem in result.problems.take(6))
              Text(problem, style: const TextStyle(fontSize: 14)),
            if (result.problems.length > 6)
              Text('… and ${result.problems.length - 6} more'),
          ],
          if (result.count == 0) ...[
            const SizedBox(height: 12),
            const Text(
              'Check the file uses the template columns: day, start, '
              'end, subject, lecturer, group, enrolled.',
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        if (result.count > 0) ...[
          TextButton(
            onPressed: chosen == null
                ? null
                : () => Navigator.of(context).pop(('add', chosen!)),
            child: const Text('Add'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(88, 48)),
            onPressed: chosen == null
                ? null
                : () => Navigator.of(context).pop(('replace', chosen!)),
            child: const Text('Replace'),
          ),
        ],
      ],
    );
  }
}
