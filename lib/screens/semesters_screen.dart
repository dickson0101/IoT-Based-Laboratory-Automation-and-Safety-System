import 'package:flutter/material.dart';

import '../logic/lab_time.dart';
import '../models/semester.dart';
import '../state/lab_state.dart';
import '../theme/app_theme.dart';
import '../widgets/action_feedback.dart';
import '../widgets/ui_kit.dart';

/// Every semester, each with its own timetable. Tapping one shows it on
/// Schedule; administrators add, rename, move and delete them.
class SemestersScreen extends StatelessWidget {
  const SemestersScreen({super.key});

  /// Opens the list; the semester picked, if any, to show on Schedule.
  static Future<Semester?> open(BuildContext context) => Navigator.of(
    context,
  ).push<Semester>(MaterialPageRoute(builder: (_) => const SemestersScreen()));

  @override
  Widget build(BuildContext context) {
    final lab = LabScope.of(context);
    final today = LabTime.key(LabTime.day(lab.labNow));
    final list = [
      for (final s in lab.semesters)
        if (s.from != null) s,
    ];

    return Scaffold(
      appBar: AppBar(title: const Text('Semesters')),
      floatingActionButton: lab.isAdmin
          ? FloatingActionButton.extended(
              onPressed: () => showSemesterForm(context),
              icon: const Icon(Icons.add),
              label: const Text('New semester'),
            )
          : null,
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
          children: [
            const Hint(
              'Each semester has its own timetable. The day decides which '
              "semester's classes count, on the board too.",
            ),
            const SizedBox(height: 14),
            if (list.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 32),
                child: Text(
                  lab.isAdmin
                      ? 'No semester yet. Add one, then its classes.'
                      : 'No semester yet.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppTheme.muted(context)),
                ),
              ),
            for (final s in list.reversed)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _SemesterTile(
                  semester: s,
                  state: s.covers(today)
                      ? 'Now'
                      : s.from!.compareTo(today) > 0
                      ? 'Coming'
                      : 'Over',
                  onShow: () => Navigator.of(context).pop(s),
                  onEdit: lab.isAdmin
                      ? () => showSemesterForm(context, existing: s)
                      : null,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SemesterTile extends StatelessWidget {
  const _SemesterTile({
    required this.semester,
    required this.state,
    required this.onShow,
    this.onEdit,
  });

  final Semester semester;
  final String state;
  final VoidCallback onShow;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final now = state == 'Now';
    final color = now ? theme.colorScheme.primary : AppTheme.muted(context);
    return Material(
      color: now
          ? theme.colorScheme.primaryContainer.withValues(alpha: 0.5)
          : theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onShow,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
          child: Row(
            children: [
              Icon(Icons.school_outlined, color: color, size: 32),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          semester.name,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: color.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            state,
                            style: TextStyle(
                              color: color,
                              fontWeight: FontWeight.w700,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(semester.dates),
                    Text(
                      '${semester.classCount} '
                      'class${semester.classCount == 1 ? '' : 'es'} a week',
                      style: AppTheme.label(context),
                    ),
                  ],
                ),
              ),
              if (onEdit != null)
                IconButton(
                  onPressed: onEdit,
                  icon: const Icon(Icons.edit_outlined),
                  tooltip: 'Edit semester',
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Add a semester, or change one's name and days.
Future<void> showSemesterForm(BuildContext context, {Semester? existing}) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => SemesterFormSheet(existing: existing),
    );

class SemesterFormSheet extends StatefulWidget {
  const SemesterFormSheet({super.key, this.existing});

  final Semester? existing;

  @override
  State<SemesterFormSheet> createState() => _SemesterFormSheetState();
}

class _SemesterFormSheetState extends State<SemesterFormSheet> {
  late final _name = TextEditingController(text: widget.existing?.name);
  late String? _from = widget.existing?.from;
  late String? _to = widget.existing?.to;

  /// A semester whose classes the new one starts with; null: none.
  String? _copyId;
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _pick({required bool start}) async {
    final lab = LabScope.of(context);
    final now = LabTime.day(lab.labNow);
    final current = start ? _from : _to;
    final initial = current != null
        ? LabTime.dayOf(current)
        : !start && _from != null
        ? LabTime.dayOf(_from!).add(const Duration(days: 7 * 14 - 1))
        : now;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 3),
      helpText: start ? 'First day' : 'Last day',
    );
    if (picked == null) return;
    final key = LabTime.key(
      DateTime.utc(picked.year, picked.month, picked.day),
    );
    setState(() => start ? _from = key : _to = key);
  }

  Future<void> _save() async {
    final lab = LabScope.of(context);
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    final existing = widget.existing;
    Semester? copyFrom;
    for (final s in lab.semesters) {
      if (s.id == _copyId) copyFrom = s;
    }
    final error = await lab.saveSemester(
      Semester(
        id: existing?.id ?? lab.newSemesterId(),
        name: _name.text,
        from: _from,
        to: _to,
        week: existing?.week ?? const {},
      ),
      copyFrom: existing == null ? copyFrom : null,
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
    showMessage(messenger, existing == null ? 'Semester added.' : 'Saved.');
  }

  Future<void> _delete() async {
    final lab = LabScope.of(context);
    final s = widget.existing!;
    final navigator = Navigator.of(context);
    final yes = await confirmAction(
      context,
      title: 'Delete ${s.name}?',
      message:
          'Its ${s.classCount} weekly classes go with it. Bookings stay '
          'as they are.',
      action: 'Delete',
    );
    if (!yes || !mounted) return;
    final ok = await runAction(
      context,
      lab.removeSemester(s),
      done: 'Semester deleted.',
    );
    if (ok && mounted) navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final lab = LabScope.of(context);
    final existing = widget.existing;
    final others = [
      for (final s in lab.semesters)
        if (s.from != null && s.classCount > 0) s,
    ];

    return SheetBody(
      title: existing == null ? 'New semester' : 'Edit ${existing.name}',
      children: [
        TextField(
          controller: _name,
          maxLength: Semester.maxName,
          decoration: const InputDecoration(
            labelText: 'Name',
            hintText: 'e.g. Semester 2, 2026/27',
          ),
        ),
        const SizedBox(height: 6),
        DayButton('First day', _from, onPressed: () => _pick(start: true)),
        const SizedBox(height: 10),
        DayButton('Last day', _to, onPressed: () => _pick(start: false)),
        if (existing == null && others.isNotEmpty) ...[
          const SizedBox(height: 16),
          DropdownButtonFormField<String?>(
            initialValue: _copyId,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Classes'),
            items: [
              const DropdownMenuItem(value: null, child: Text('Start empty')),
              for (final s in others)
                DropdownMenuItem(
                  value: s.id,
                  child: Text(
                    'Copy ${s.classCount} from ${s.name}',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: (id) => setState(() => _copyId = id),
          ),
        ],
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
            label: const Text('Delete semester'),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
          ),
        ],
      ],
    );
  }
}
