import 'package:flutter/material.dart';

import '../data/mock_data.dart';
import '../models/lab_models.dart';
import '../state/lab_state.dart';
import '../theme/app_theme.dart';
import '../widgets/ui_kit.dart';
import '../widgets/schedule_card.dart';

/// Weekly teaching schedule for the laboratory.
class TimetableScreen extends StatefulWidget {
  const TimetableScreen({super.key});

  @override
  State<TimetableScreen> createState() => _TimetableScreenState();
}

class _TimetableScreenState extends State<TimetableScreen> {
  final Map<int, List<ScheduleEntry>> _schedule = MockData.schedule();

  int _selectedDay = 0;
  int _weekOffset = 0;

  List<ScheduleEntry> get _entriesForDay => _schedule[_selectedDay] ?? const [];

  String get _weekLabel {
    if (_weekOffset == 0) return 'This week';
    if (_weekOffset == 1) return 'Next week';
    if (_weekOffset == -1) return 'Last week';
    return _weekOffset > 0
        ? '$_weekOffset weeks ahead'
        : '${_weekOffset.abs()} weeks ago';
  }

  /// Monday of the currently displayed week.
  DateTime get _mondayOfWeek {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day)
        .subtract(Duration(days: now.weekday - 1))
        .add(Duration(days: 7 * _weekOffset));
  }

  String get _weekRange {
    final monday = _mondayOfWeek;
    final sunday = monday.add(const Duration(days: 6));
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${monday.day} ${months[monday.month - 1]} - '
        '${sunday.day} ${months[sunday.month - 1]} ${sunday.year}';
  }

  /// Jump straight to any week instead of stepping one at a time.
  Future<void> _pickWeek() async {
    final today = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _mondayOfWeek,
      firstDate: DateTime(today.year - 1),
      lastDate: DateTime(today.year + 2),
      helpText: 'Jump to week',
    );
    if (picked == null || !mounted) return;

    final thisMonday = DateTime(
      today.year,
      today.month,
      today.day,
    ).subtract(Duration(days: today.weekday - 1));
    final pickedMonday = DateTime(
      picked.year,
      picked.month,
      picked.day,
    ).subtract(Duration(days: picked.weekday - 1));

    setState(() {
      _weekOffset = pickedMonday.difference(thisMonday).inDays ~/ 7;
      _selectedDay = picked.weekday - 1;
    });
  }

  Future<void> _openForm({ScheduleEntry? existing}) async {
    final result = await showModalBottomSheet<ScheduleEntry>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _ScheduleFormSheet(existing: existing),
    );
    if (result == null || !mounted) return;

    setState(() {
      final list = List<ScheduleEntry>.from(_entriesForDay);
      final index = list.indexWhere((e) => e.id == result.id);
      if (index >= 0) {
        list[index] = result;
      } else {
        list.add(result);
      }
      _schedule[_selectedDay] = list;
    });

    showAppSnackBar(
      context,
      existing == null
          ? '"${result.subject}" added to the timetable.'
          : '"${result.subject}" updated.',
    );
  }

  Future<void> _confirmDelete(ScheduleEntry entry) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete schedule?'),
        content: Text(
          'This removes "${entry.subject}" from the schedule for '
          '${MockData.weekdays[_selectedDay]}.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;
    setState(() {
      _schedule[_selectedDay] = _entriesForDay
          .where((e) => e.id != entry.id)
          .toList();
    });
    if (!mounted) return;
    showAppSnackBar(context, '"${entry.subject}" removed from the timetable.');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = AppTheme.muted(context);
    final entries = _entriesForDay;

    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openForm(),
        elevation: 0,
        icon: const Icon(Icons.add, size: 20),
        label: const Text('Add class'),
      ),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            PageHeading(
              title: 'Timetable',
              subtitle: _weekRange,
              showBack: true,
              actions: [
                IconButton(
                  onPressed: () => setState(() => _weekOffset--),
                  icon: const Icon(Icons.chevron_left),
                  tooltip: 'Previous week',
                ),
                IconButton(
                  onPressed: () => setState(() => _weekOffset++),
                  icon: const Icon(Icons.chevron_right),
                  tooltip: 'Next week',
                ),
              ],
            ),
            Container(
              width: double.infinity,
              color: theme.colorScheme.surface,
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      // Tap the week to jump to any date directly.
                      Expanded(
                        child: InkWell(
                          onTap: _pickWeek,
                          borderRadius: BorderRadius.circular(6),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 2),
                            child: Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    _weekLabel,
                                    style: theme.textTheme.titleSmall,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Icon(
                                  Icons.arrow_drop_down,
                                  size: 20,
                                  color: muted,
                                ),
                                const SizedBox(width: 4),
                                Flexible(
                                  child: Text(
                                    _weekRange,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: muted,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      if (_weekOffset != 0)
                        TextButton(
                          onPressed: () => setState(() {
                            _weekOffset = 0;
                            _selectedDay = DateTime.now().weekday - 1;
                          }),
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          child: const Text('Today'),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (var i = 0; i < MockData.weekdayShort.length; i++)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ChoiceChip(
                              label: Text(MockData.weekdayShort[i]),
                              selected: _selectedDay == i,
                              onSelected: (_) =>
                                  setState(() => _selectedDay = i),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: AppTheme.line(context)),
            Expanded(
              child: entries.isEmpty
                  ? EmptyState(
                      icon: Icons.event_available_outlined,
                      title: 'No classes on ${MockData.weekdays[_selectedDay]}',
                      message:
                          'The laboratory stays in energy-saving mode until '
                          'the next scheduled class.',
                      action: OutlinedButton.icon(
                        onPressed: () => _openForm(),
                        icon: const Icon(Icons.add, size: 18),
                        label: const Text('Add a class'),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 42),
                          padding: const EdgeInsets.symmetric(horizontal: 18),
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
                      itemCount: entries.length + 1,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        if (index == 0) {
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 4, left: 2),
                            child: Text(
                              '${entries.length} class'
                              '${entries.length == 1 ? '' : 'es'} scheduled',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: muted,
                              ),
                            ),
                          );
                        }
                        final entry = entries[index - 1];
                        return ScheduleCard(
                          entry: entry,
                          preparationMinutes: MockData.roomPreparationMinutes,
                          onEdit: () => _openForm(existing: entry),
                          onDelete: () => _confirmDelete(entry),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Bottom-sheet form for adding or editing a class.
class _ScheduleFormSheet extends StatefulWidget {
  const _ScheduleFormSheet({this.existing});

  final ScheduleEntry? existing;

  @override
  State<_ScheduleFormSheet> createState() => _ScheduleFormSheetState();
}

class _ScheduleFormSheetState extends State<_ScheduleFormSheet> {
  late final TextEditingController _subject;
  late final TextEditingController _lecturer;
  late final TextEditingController _group;
  late String _start;
  late String _end;

  static const _times = [
    '8:00 AM',
    '9:00 AM',
    '10:00 AM',
    '11:00 AM',
    '12:00 PM',
    '1:00 PM',
    '2:00 PM',
    '3:00 PM',
    '4:00 PM',
    '5:00 PM',
  ];

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _subject = TextEditingController(text: existing?.subject ?? '');
    _lecturer = TextEditingController(text: existing?.lecturer ?? '');
    _group = TextEditingController(text: existing?.group ?? '');
    _start = _times.contains(existing?.startTime)
        ? existing!.startTime
        : '9:00 AM';
    _end = _times.contains(existing?.endTime) ? existing!.endTime : '11:00 AM';
  }

  @override
  void dispose() {
    _subject.dispose();
    _lecturer.dispose();
    _group.dispose();
    super.dispose();
  }

  void _save() {
    final subject = _subject.text.trim();
    if (subject.isEmpty) {
      showAppSnackBar(context, 'Please enter a subject name.');
      return;
    }
    final existing = widget.existing;
    final entry = ScheduleEntry(
      id: existing?.id ?? 'sch-local-${DateTime.now().millisecondsSinceEpoch}',
      subject: subject,
      startTime: _start,
      endTime: _end,
      lecturer: _lecturer.text.trim().isEmpty
          ? 'To be assigned'
          : _lecturer.text.trim(),
      room: LabScope.of(context).lab.name,
      status: existing?.status ?? ScheduleStatus.upcoming,
      group: _group.text.trim().isEmpty ? null : _group.text.trim(),
    );
    Navigator.of(context).pop(entry);
  }

  @override
  Widget build(BuildContext context) {
    final isEditing = widget.existing != null;
    final viewInsets = MediaQuery.viewInsetsOf(context).bottom;

    return Padding(
      padding: EdgeInsets.only(bottom: viewInsets),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                isEditing ? 'Edit class' : 'Add class',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 4),
              Text(
                'Scheduled in ${LabScope.of(context).lab.name}.',
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: AppTheme.muted(context)),
              ),
              const SizedBox(height: 20),
              TextField(
                controller: _subject,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Subject',
                  hintText: 'e.g. Software Engineering',
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _start,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Start'),
                      items: [
                        for (final t in _times)
                          DropdownMenuItem(value: t, child: Text(t)),
                      ],
                      onChanged: (value) =>
                          setState(() => _start = value ?? _start),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _end,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'End'),
                      items: [
                        for (final t in _times)
                          DropdownMenuItem(value: t, child: Text(t)),
                      ],
                      onChanged: (value) =>
                          setState(() => _end = value ?? _end),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Builder(
                builder: (context) {
                  final staff = LabScope.of(context).teachingStaff;
                  final names = [for (final u in staff) u.name];
                  // An entry may already name somebody who has since left.
                  final current = _lecturer.text.trim();
                  if (current.isNotEmpty && !names.contains(current)) {
                    names.insert(0, current);
                  }

                  return DropdownButtonFormField<String>(
                    initialValue: current.isEmpty ? null : current,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Lecturer',
                      hintText: 'Choose from staff',
                    ),
                    items: [
                      for (final name in names)
                        DropdownMenuItem(
                          value: name,
                          child: Text(name, overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: (value) =>
                        setState(() => _lecturer.text = value ?? ''),
                  );
                },
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _group,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(
                  labelText: 'Student group (optional)',
                  hintText: 'e.g. Group SE-2A',
                ),
              ),
              const SizedBox(height: 14),
              Builder(
                builder: (context) {
                  final lab = LabScope.of(context).lab;
                  final muted = AppTheme.muted(context);
                  return Row(
                    children: [
                      Icon(Icons.meeting_room_outlined, size: 15, color: muted),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Text(
                          'Scheduled in ${lab.name}, the only room this '
                          'system monitors.',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: muted),
                        ),
                      ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(48),
                      ),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      onPressed: _save,
                      child: Text(isEditing ? 'Save changes' : 'Add class'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
