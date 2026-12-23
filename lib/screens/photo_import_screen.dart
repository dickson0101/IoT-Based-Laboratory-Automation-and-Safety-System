import 'package:flutter/material.dart';

import '../logic/timetable_csv.dart';
import '../logic/timetable_photo.dart';
import '../models/lab_models.dart';
import '../theme/app_theme.dart';

/// The classes read from a timetable photo, to check before anything is
/// saved. Each can be fixed or removed; "Continue" hands the rows back, and
/// the usual Replace or Add question follows.
class PhotoImportReview extends StatefulWidget {
  const PhotoImportReview({super.key, required this.found, required this.room});

  final PhotoTimetable found;

  /// The lab's name, as the CSV check needs it.
  final String room;

  @override
  State<PhotoImportReview> createState() => _PhotoImportReviewState();
}

class _PhotoImportReviewState extends State<PhotoImportReview> {
  late final List<List<String>> _rows = [
    for (final row in widget.found.rows) [...row],
  ];

  /// What is wrong with [row], in the CSV check's words, or null.
  String? _problem(List<String> row) {
    final result = TimetableCsv.parse(
      TimetableCsv.fromRows([row]),
      room: widget.room,
    );
    final problem = result.problems.firstOrNull;
    return problem?.replaceFirst(RegExp(r'^Line \d+: '), '');
  }

  Future<void> _edit(int index) async {
    final edited = await showDialog<List<String>>(
      context: context,
      builder: (_) => _RowDialog(row: _rows[index]),
    );
    if (edited != null) setState(() => _rows[index] = edited);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = AppTheme.muted(context);
    final good = _rows.where((r) => _problem(r) == null).length;
    final note = widget.found.note;
    final warnings = TimetablePhoto.warnings(_rows);
    final toCheck = warnings.whereType<String>().length;

    return Scaffold(
      appBar: AppBar(title: const Text('Check the classes')),
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: [
            Text(
              'Read from your photo. Compare each class with the timetable: '
              'tap one to fix it, or remove it. Nothing is saved yet.',
              style: theme.textTheme.bodyLarge,
            ),
            if (note != null) ...[
              const SizedBox(height: 12),
              Material(
                color: theme.brightness == Brightness.dark
                    ? const Color(0xFF3A2E10)
                    : const Color(0xFFFFF4D6),
                borderRadius: BorderRadius.circular(AppTheme.radius),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.info_outline),
                      const SizedBox(width: 10),
                      Expanded(child: Text('Unsure: $note')),
                    ],
                  ),
                ),
              ),
            ],
            if (toCheck > 0) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  const Icon(Icons.flag_outlined, color: Color(0xFFB26A00)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '$toCheck class${toCheck == 1 ? '' : 'es'} to check '
                      'against the photo (marked below).',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: const Color(0xFFB26A00),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 16),
            if (_rows.isEmpty)
              Text(
                'No classes left. Go back and try another photo.',
                style: theme.textTheme.bodyLarge?.copyWith(color: muted),
              ),
            for (var i = 0; i < _rows.length; i++)
              _RowCard(
                row: _rows[i],
                problem: _problem(_rows[i]),
                warning: warnings[i],
                onTap: () => _edit(i),
                onRemove: () => setState(() => _rows.removeAt(i)),
              ),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton(
            onPressed: good == 0
                ? null
                : () => Navigator.of(context).pop(_rows),
            child: Text(
              good == 0
                  ? 'No classes ready'
                  : 'Continue with $good class${good == 1 ? '' : 'es'}',
            ),
          ),
        ),
      ),
    );
  }
}

class _RowCard extends StatelessWidget {
  const _RowCard({
    required this.row,
    required this.problem,
    required this.onTap,
    required this.onRemove,
    this.warning,
  });

  final List<String> row;
  final String? problem;

  /// Something to check against the photo; it does not stop the import.
  final String? warning;
  final VoidCallback onTap;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = AppTheme.muted(context);
    final error = theme.colorScheme.error;
    final [day, start, end, subject, lecturer, group, ...rest] = row;
    final code = rest.isEmpty ? '' : rest.first;
    final weeks = WeekPattern.parse(rest.length > 1 ? rest[1] : null);
    final problem = this.problem;

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      clipBehavior: Clip.antiAlias,
      shape: problem == null && warning == null
          ? null
          : RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppTheme.radius),
              side: BorderSide(
                color: problem != null ? error : const Color(0xFFB26A00),
                width: 1.5,
              ),
            ),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      [
                        if (code.isNotEmpty) code,
                        subject.isEmpty ? 'No subject' : subject,
                      ].join('  '),
                      style: theme.textTheme.titleMedium,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${day.isEmpty ? 'No day' : day} · $start–$end'
                      '${weeks == WeekPattern.every ? '' : ' · ${weeks.label}'}',
                      style: theme.textTheme.bodyMedium,
                    ),
                    if (lecturer.isNotEmpty || group.isNotEmpty)
                      Text(
                        [
                          lecturer,
                          group,
                        ].where((s) => s.isNotEmpty).join(' · '),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: muted,
                        ),
                      ),
                    if (warning case final w? when problem == null) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Check: $w',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: const Color(0xFFB26A00),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                    if (problem != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        '$problem Tap to fix, or it will be skipped.',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: error,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              IconButton(
                onPressed: onRemove,
                tooltip: 'Remove',
                icon: const Icon(Icons.close),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Fixing one class read from the photo.
class _RowDialog extends StatefulWidget {
  const _RowDialog({required this.row});

  final List<String> row;

  @override
  State<_RowDialog> createState() => _RowDialogState();
}

class _RowDialogState extends State<_RowDialog> {
  static const _days = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];

  late String? _day = switch (TimetableCsv.dayIndex(widget.row[0])) {
    null => null,
    final i => _days[i],
  };
  late final _start = TextEditingController(text: widget.row[1]);
  late final _end = TextEditingController(text: widget.row[2]);
  late final _subject = TextEditingController(text: widget.row[3]);
  late final _lecturer = TextEditingController(text: widget.row[4]);
  late final _group = TextEditingController(text: widget.row[5]);
  late final _code = TextEditingController(
    text: widget.row.length > 6 ? widget.row[6] : '',
  );
  late WeekPattern _weeks = WeekPattern.parse(
    widget.row.length > 7 ? widget.row[7] : null,
  );

  @override
  void dispose() {
    for (final c in [_start, _end, _subject, _lecturer, _group, _code]) {
      c.dispose();
    }
    super.dispose();
  }

  Widget _field(TextEditingController c, String label, {String? hint}) =>
      Padding(
        padding: const EdgeInsets.only(top: 12),
        child: TextField(
          controller: c,
          decoration: InputDecoration(labelText: label, hintText: hint),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Fix this class'),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<String>(
            initialValue: _day,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Day'),
            items: [
              for (final d in _days) DropdownMenuItem(value: d, child: Text(d)),
            ],
            onChanged: (d) => setState(() => _day = d),
          ),
          _field(_start, 'Starts', hint: '09:00'),
          _field(_end, 'Ends', hint: '11:00'),
          _field(_code, 'Course code'),
          _field(_subject, 'Subject'),
          _field(_lecturer, 'Lecturer'),
          _field(_group, 'Group'),
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: DropdownButtonFormField<WeekPattern>(
              initialValue: _weeks,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Weeks'),
              items: [
                for (final w in WeekPattern.values)
                  DropdownMenuItem(value: w, child: Text(w.label)),
              ],
              onChanged: (w) => setState(() => _weeks = w ?? _weeks),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop([
            _day ?? '',
            _start.text.trim(),
            _end.text.trim(),
            _subject.text.trim(),
            _lecturer.text.trim(),
            _group.text.trim(),
            _code.text.trim().toUpperCase(),
            _weeks == WeekPattern.every ? '' : _weeks.code,
          ]),
          child: const Text('Done'),
        ),
      ],
    );
  }
}
