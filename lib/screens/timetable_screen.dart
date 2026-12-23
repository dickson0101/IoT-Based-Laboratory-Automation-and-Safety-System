import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../data/groq_client.dart';
import '../data/sheet_file.dart';
import '../data/timetable_photo_reader.dart';
import '../logic/free_times.dart';
import '../logic/history_export.dart';
import '../logic/lab_time.dart';
import '../logic/timetable_csv.dart';
import '../logic/timetable_photo.dart';
import '../models/booking.dart';
import '../models/lab_models.dart';
import '../models/semester.dart';
import '../state/lab_state.dart';
import '../theme/app_theme.dart';
import '../widgets/action_feedback.dart';
import '../widgets/agenda_row.dart';
import '../widgets/file_actions.dart';
import '../widgets/schedule_card.dart';
import '../widgets/ui_kit.dart';
import '../widgets/week_grid.dart';
import 'booking_change_sheets.dart';
import 'booking_requests_screen.dart';
import 'booking_sheet.dart';
import 'class_form_sheet.dart';
import 'import_dialog.dart';
import 'photo_import_screen.dart';
import 'semesters_screen.dart';

/// The Schedule tab: classes, bookings and the free times that can be booked.
class TimetableScreen extends StatefulWidget {
  const TimetableScreen({super.key});

  @override
  State<TimetableScreen> createState() => _TimetableScreenState();
}

class _TimetableScreenState extends State<TimetableScreen> {
  /// Null means today, which stays right past midnight.
  DateTime? _picked;

  DateTime _day(LabState lab) => _picked ?? LabTime.day(lab.labNow);

  void _pick(LabState lab, DateTime day) {
    final value = LabTime.day(day);
    setState(() => _picked = value == LabTime.day(lab.labNow) ? null : value);
  }

  /// The semester of the day shown, or null after saying there is none.
  Future<Semester?> _semesterHere(LabState lab) async {
    final semester = lab.semesterOn(_day(lab));
    if (semester != null) return semester;
    final open = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: const Icon(Icons.school_outlined),
        title: const Text('No semester on this day'),
        content: const Text(
          'Classes belong to a semester. Add the semester first, or pick a '
          'day inside one.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Close'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Semesters'),
          ),
        ],
      ),
    );
    if (open == true && mounted) await _openSemesters(lab);
    return null;
  }

  Future<void> _openSemesters(LabState lab) async {
    final picked = await SemestersScreen.open(context);
    if (picked == null || !mounted) return;
    final today = LabTime.day(lab.labNow);
    _pick(lab, picked.covers(LabTime.key(today)) ? today : picked.firstDay!);
  }

  Future<void> _editClass({ScheduleEntry? existing}) async {
    final lab = LabScope.of(context);
    final semester = await _semesterHere(lab);
    if (semester == null || !mounted) return;
    final weekday = _day(lab).weekday - 1;
    final picked = await showModalBottomSheet<(int, ScheduleEntry)>(
      context: context,
      isScrollControlled: true,
      builder: (_) => ClassFormSheet(
        weekday: weekday,
        existing: existing,
        semester: semester,
      ),
    );
    if (picked == null || !mounted) return;
    final (day, result) = picked;
    final clear = await _confirmOverBookings(lab, {
      day: [result],
    }, within: semester);
    if (!clear || !mounted) return;
    await runAction(
      context,
      existing != null && day != weekday
          ? lab.moveClass(weekday, day, result, into: semester)
          : lab.putClass(day, result, into: semester),
      done: existing == null
          ? '"${result.subject}" added every ${LabTime.weekdays[day]} '
                'in ${semester.name}.'
          : '"${result.subject}" saved, every ${LabTime.weekdays[day]}.',
    );
  }

  Future<void> _deleteClass(ScheduleEntry entry) async {
    final lab = LabScope.of(context);
    final weekday = _day(lab).weekday - 1;
    final semester = lab.semesterOn(_day(lab));
    if (semester == null) return;
    final yes = await confirmAction(
      context,
      title: 'Delete class?',
      message:
          'This removes "${entry.subject}" from every '
          '${LabTime.weekdays[weekday]} in ${semester.name}.',
      action: 'Delete',
    );
    if (!yes || !mounted) return;
    await runAction(
      context,
      lab.removeClass(weekday, entry.id, into: semester),
    );
  }

  /// Lecturers in the file with no account cannot cancel their own
  /// classes: say who, so they can be added in People first.
  Future<bool> _confirmLecturers(
    LabState lab,
    Map<int, List<ScheduleEntry>> classes,
  ) async {
    final missing = lab.lecturersWithoutAccount(classes);
    if (missing.isEmpty) return true;
    final shown = [
      ...missing.take(6),
      if (missing.length > 6) 'and ${missing.length - 6} more',
    ];
    final go = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: const Icon(Icons.person_off_outlined),
        title: Text(
          missing.length == 1
              ? '1 lecturer has no account'
              : '${missing.length} lecturers have no account',
        ),
        content: Text(
          '${shown.join('\n')}\n\nAdd them in People as Lecturer, with '
          'the same name as in the timetable. Until then they cannot cancel '
          'their own classes.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Add them first'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Import anyway'),
          ),
        ],
      ),
    );
    return go == true;
  }

  /// Bookings still to come that the classes would sit on. The
  /// administrator can cancel them at once (each person is told why, like
  /// any cancellation), keep them, or stop.
  Future<bool> _confirmOverBookings(
    LabState lab,
    Map<int, List<ScheduleEntry>> classes, {
    Semester? within,
  }) async {
    final under = lab.bookingsUnder(classes, within: within);
    if (under.isEmpty) return true;
    final lines = [
      for (final b in under.take(5))
        '${LabTime.date(b.day)}, ${LabTime.span(b.startMinute, b.endMinute)}: ${b.byName}',
      if (under.length > 5) 'and ${under.length - 5} more',
    ];
    final choice = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: const Icon(Icons.event_busy_outlined),
        title: Text(
          '${under.length} booking${under.length == 1 ? '' : 's'} at the '
          'same time',
        ),
        content: Text(
          '${lines.join('\n')}\n\nCancel them? Each person gets the usual '
          'notice: "A class is now at this time."',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop('stop'),
            child: const Text('Stop'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop('keep'),
            child: const Text('Keep them'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop('cancel'),
            child: const Text('Cancel them'),
          ),
        ],
      ),
    );
    if (choice == null || choice == 'stop' || !mounted) return false;
    if (choice == 'cancel') {
      final messenger = ScaffoldMessenger.of(context);
      var failed = 0;
      for (final b in under) {
        final error = await lab.cancelBooking(
          b,
          reason: 'A class is now at this time.',
        );
        if (error != null) failed++;
      }
      showMessage(
        messenger,
        failed == 0
            ? 'Cancelled ${under.length} and told them.'
            : '$failed could not be cancelled. Check Schedule.',
      );
    }
    return true;
  }

  Future<void> _cancel(Booking booking) async {
    final lab = LabScope.of(context);
    if (booking.byId != lab.me?.id) {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (_) => CancelBookingSheet(booking: booking),
      );
      return;
    }
    final yes = await confirmAction(
      context,
      title: 'Cancel booking?',
      message:
          '"${booking.purpose}" will be free for others. Cancelled before '
          'it starts, it is not a no-show.',
      action: 'Cancel it',
    );
    if (!yes || !mounted) return;
    await runAction(context, lab.cancelBooking(booking), done: 'Cancelled.');
  }

  Future<void> _book(DateTime day, TimeRange range) {
    final lab = LabScope.of(context);
    final me = lab.me;
    final open = me == null || lab.isAdmin ? null : lab.openBookingOf(me.id);
    if (open != null) {
      return showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          icon: const Icon(Icons.event_busy_outlined),
          title: const Text('One booking at a time'),
          content: Text(LabState.oneAtATime(open)),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('OK'),
            ),
          ],
        ),
      );
    }
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => BookingSheet(day: day, range: range),
    );
  }

  /// Reads a CSV or Excel file, shows what it found, and replaces or adds to
  /// the timetable only once the person confirms.
  Future<void> _importCsv() async {
    final lab = LabScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final TimetableImport result;
    try {
      final file = await pickSheetFile(
        'Choose a timetable: CSV (.csv) or Excel (.xlsx)',
      );
      if (file == null) return;
      final text = file.excel
          ? TimetableCsv.fromTable(readSheet(file.bytes, excel: true))
          : utf8.decode(file.bytes, allowMalformed: true);
      result = TimetableCsv.parse(text, room: lab.settings.title);
    } catch (error) {
      debugPrint('CSV not read: $error');
      showMessage(messenger, 'Could not open the file.');
      return;
    }
    if (!mounted) return;
    await _confirmImport(result, what: 'file');
  }

  /// A photo of a timetable: the phone reads the text, Groq arranges it into
  /// classes, the person checks them, and then the usual Replace or Add.
  Future<void> _importPhoto() async {
    final lab = LabScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    if (kIsWeb) {
      showMessage(messenger, 'Import from photo works in the phone app.');
      return;
    }
    if (!GroqClient.configured) {
      showMessage(
        messenger,
        'Photo import is not set up: this app was built without a Groq key.',
      );
      return;
    }
    final source = await choosePhotoSource(
      context,
      cameraHint: 'Straight on, the whole timetable in view',
      gallery: 'Choose a picture or screenshot',
    );
    if (source == null || !mounted) return;
    final XFile? picture;
    try {
      picture = await ImagePicker().pickImage(
        source: source,
        maxWidth: 2400,
        imageQuality: 90,
      );
    } catch (error) {
      debugPrint('Photo not taken: $error');
      showMessage(messenger, 'Could not open the camera or pictures.');
      return;
    }
    if (picture == null || !mounted) return;

    PhotoTimetable? found;
    String? failure;
    try {
      found = await showWaiting(
        context,
        'Reading the timetable…',
        () => readTimetablePhoto(picture!.path),
      );
    } on GroqException catch (error) {
      failure = error.message;
    } catch (error) {
      debugPrint('Photo not read: $error');
      failure = 'The photo could not be read. Try again.';
    }
    if (!mounted) return;
    if (found == null) {
      showMessage(messenger, failure ?? 'The photo could not be read.');
      return;
    }
    if (found.rows.isEmpty) {
      showMessage(
        messenger,
        'No classes were found in the photo. Try a clearer one.',
      );
      return;
    }
    final rows = await Navigator.of(context).push<List<List<String>>>(
      MaterialPageRoute(
        builder: (_) =>
            PhotoImportReview(found: found!, room: lab.settings.title),
      ),
    );
    if (rows == null || !mounted) return;
    await _confirmImport(
      TimetableCsv.parse(TimetableCsv.fromRows(rows), room: lab.settings.title),
      what: 'photo',
    );
  }

  /// What was read, which semester it is for, then Replace, Add or Cancel;
  /// nothing changes before. Any semester can be chosen, so next
  /// semester's classes can go in early.
  Future<void> _confirmImport(
    TimetableImport result, {
    required String what,
  }) async {
    final lab = LabScope.of(context);
    final picked = await showDialog<(String, Semester)>(
      context: context,
      builder: (_) => ImportDialog(
        result: result,
        what: what,
        initial: lab.semesterOn(_day(lab)) ?? lab.currentSemester,
      ),
    );
    if (picked == null || !mounted) return;
    final (choice, semester) = picked;
    if (!await _confirmLecturers(lab, result.schedule) || !mounted) return;
    final clear = await _confirmOverBookings(
      lab,
      result.schedule,
      within: semester,
    );
    if (!clear || !mounted) return;
    final ok = await runAction(
      context,
      lab.importClasses(
        result.schedule,
        replace: choice == 'replace',
        into: semester,
      ),
      done: '${result.count} classes imported into ${semester.name}.',
    );
    // Show where they went.
    if (ok && mounted && lab.semesterOn(_day(lab))?.id != semester.id) {
      final today = LabTime.day(lab.labNow);
      _pick(
        lab,
        semester.covers(LabTime.key(today)) ? today : semester.firstDay!,
      );
    }
  }

  /// Import: a photo, a file, or a template to fill in first.
  Future<void> _importMenu() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) {
        Widget item(IconData icon, String title, String sub, String value) =>
            ListTile(
              leading: Icon(icon),
              title: Text(title),
              subtitle: Text(sub),
              onTap: () => Navigator.of(sheetContext).pop(value),
            );
        return SafeArea(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                item(
                  Icons.document_scanner_outlined,
                  'From a photo',
                  'AI reads a printed timetable',
                  'photo',
                ),
                item(
                  Icons.upload_file_outlined,
                  'From an Excel or CSV file',
                  '.xlsx or .csv',
                  'file',
                ),
                const Divider(),
                item(
                  Icons.grid_on_outlined,
                  'Excel template',
                  'Fill it in, then import it',
                  'xlsx',
                ),
                item(
                  Icons.description_outlined,
                  'CSV template',
                  'Fill it in, then import it',
                  'csv',
                ),
                const Padding(
                  padding: EdgeInsets.fromLTRB(20, 4, 20, 12),
                  child: Hint(
                    'Columns: day, start, end, subject, lecturer, group, '
                    'enrolled, code, weeks (all, odd or even).',
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
    switch (choice) {
      case 'photo':
        await _importPhoto();
      case 'file':
        await _importCsv();
      case 'xlsx':
        await _saveExcel(
          'timetable-template.xlsx',
          TimetableCsv.templateRows(),
        );
      case 'csv':
        await _saveCsv('timetable-template.csv', TimetableCsv.template());
    }
  }

  Future<void> _exportMenu(Map<int, List<ScheduleEntry>> week) async {
    final excel = await chooseExcelOrCsv(context);
    if (excel == null) return;
    if (excel) {
      await _saveExcel('timetable.xlsx', TimetableCsv.rows(week));
    } else {
      await _saveCsv('timetable.csv', TimetableCsv.export(week));
    }
  }

  Future<void> _saveExcel(String name, List<List<String>> rows) => saveFileAs(
    ScaffoldMessenger.of(context),
    title: 'Save timetable',
    name: name,
    bytes: HistoryExport.excel(
      'Timetable',
      TimetableCsv.header.split(','),
      rows,
    ),
    type: excelType,
  );

  Future<void> _saveCsv(String name, String text) => saveFileAs(
    ScaffoldMessenger.of(context),
    title: 'Save timetable',
    name: name,
    bytes: utf8.encode(text),
    type: csvType,
  );

  @override
  Widget build(BuildContext context) {
    final lab = LabScope.of(context);
    final day = _day(lab);
    final loaded = lab.scheduleLoaded && lab.bookingsLoaded;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            PageHeading(
              title: 'Schedule',
              actions: [
                if (lab.isStaff)
                  IconButton(
                    onPressed: loaded ? () => _editClass() : null,
                    icon: const Icon(Icons.add),
                    tooltip: 'Add class',
                  ),
              ],
            ),
            if (loaded) _semesterBar(lab, day),
            if (loaded) _nowLine(lab),
            WeekGrid(
              selected: day,
              today: LabTime.day(lab.labNow),
              onPick: (value) => _pick(lab, value),
              onBookFree: (day, range) => _book(day, range),
              onWholeWeek: () async {
                final picked = await Navigator.of(context).push<DateTime>(
                  MaterialPageRoute(
                    builder: (_) => WholeWeekPage(selected: day),
                  ),
                );
                if (picked != null && mounted) _pick(lab, picked);
              },
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(
                      '${LabTime.weekdays[day.weekday - 1]}, '
                      '${LabTime.date(day)}',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  ...loaded
                      ? _dayRows(lab, day)
                      : const [Text('Loading the schedule.')],
                ],
              ),
            ),
            if (lab.isStaff)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 18, 16, 0),
                child: SectionCard(
                  title: 'Timetable file',
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                  children: [
                    // Same height, whatever wraps.
                    IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            child: _FileTile(
                              icon: Icons.upload_file_outlined,
                              title: 'Import',
                              detail: 'Photo, Excel or CSV',
                              onTap: loaded ? _importMenu : null,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _FileTile(
                              icon: Icons.download_outlined,
                              title: 'Export',
                              detail: 'Excel or CSV',
                              onTap: () => _exportMenu(
                                lab.semesterOn(day)?.week ?? const {},
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// Right now in one line: in use until when, or free and bookable.
  Widget _nowLine(LabState lab) {
    final today = LabTime.day(lab.labNow);
    final minute = LabTime.minuteOf(lab.labNow);
    String? busy;
    int? until;
    for (final e in lab.classesOn(today)) {
      final start = TimetableCsv.minutesOf(e.startTime) ?? 0;
      final end = TimetableCsv.minutesOf(e.endTime) ?? 0;
      if (lab.cancelReason(today, e) == null &&
          start <= minute &&
          minute < end) {
        busy = '${e.shortName} class';
        until = end;
      }
    }
    for (final b in lab.bookingsOn(today)) {
      if (b.startMinute <= minute && minute < b.endMinute) {
        busy = 'Booked by ${b.byName}';
        until = b.endMinute;
      }
    }
    // What the room is doing right now, from the plan and the sensors.
    final someoneIn = lab.online && lab.status?.occupied == true;
    final text = busy != null
        ? '$busy until ${LabTime.hm(until!)}'
        : someoneIn
        ? 'Someone is in, nothing booked'
        : 'Free, nobody in';
    final theme = Theme.of(context);

    // One line of plain text: the time now, and what is happening.
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: LabTime.hm(minute),
              style: const TextStyle(
                fontWeight: FontWeight.w800,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
            TextSpan(
              text: '  $text',
              style: TextStyle(color: AppTheme.muted(context)),
            ),
          ],
        ),
        style: theme.textTheme.bodyMedium,
      ),
    );
  }

  /// Which semester the day shown is in, and the way to the others.
  Widget _semesterBar(LabState lab, DateTime day) {
    final theme = Theme.of(context);
    final semester = lab.semesterOn(day);
    final color = semester == null
        ? AppTheme.muted(context)
        : theme.colorScheme.primary;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: Material(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => _openSemesters(lab),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
            child: Row(
              children: [
                Icon(Icons.school_outlined, color: color, size: 28),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        semester?.name ?? 'No semester on this day',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        semester == null
                            ? 'No weekly classes'
                            : semester.dates.isEmpty
                            ? 'Every week'
                            : semester.dates,
                        style: AppTheme.label(context),
                      ),
                    ],
                  ),
                ),
                const Text('Semesters'),
                const Icon(Icons.chevron_right),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Over already: too late to cancel or put back.
  bool _isPast(LabState lab, DateTime day, int end) {
    final today = LabTime.day(lab.labNow);
    if (day.isBefore(today)) return true;
    return day == today && LabTime.minuteOf(lab.labNow) >= end;
  }

  /// The lecturer is away, say: the class is off that day only.
  Future<void> _cancelDay(DateTime day, ScheduleEntry entry) async {
    final lab = LabScope.of(context);
    final reason = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Cancel ${entry.shortName} on ${LabTime.date(day)}?'),
        content: TextField(
          controller: reason,
          maxLength: 80,
          decoration: const InputDecoration(
            labelText: 'Reason (optional)',
            hintText: 'e.g. Lecturer on leave',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Keep it'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Cancel class'),
          ),
        ],
      ),
    );
    final text = reason.text;
    reason.dispose();
    if (ok != true || !mounted) return;
    await runAction(
      context,
      lab.cancelClass(day, entry, text),
      done: 'Cancelled. No cooling for it that day.',
    );
  }

  /// Classes, bookings and free times of one day, in time order.
  List<Widget> _dayRows(LabState lab, DateTime day) {
    final minute = LabTime.minuteOf(lab.labNow);
    final isToday = LabTime.key(day) == LabTime.key(lab.labNow);
    final notes = _dayNotes(lab, day, isToday: isToday);
    final rows = [
      ..._classRows(lab, day),
      ..._bookingRows(lab, day),
      ..._changedRows(lab, day),
      ..._requestRows(lab, day),
      ..._freeRows(lab, day),
    ];
    if (rows.isEmpty) {
      return [
        ...notes,
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Text(
            'Nothing on ${LabTime.weekdays[day.weekday - 1]}, '
            '${LabTime.date(day)}.',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppTheme.muted(context)),
          ),
        ),
      ];
    }
    rows.sort((a, b) => a.start.compareTo(b.start));
    Widget spaced(Widget child) =>
        Padding(padding: const EdgeInsets.only(bottom: 10), child: child);
    // Today, what is over folds away, so the rest of the day comes first.
    final over = [
      if (isToday)
        for (final r in rows)
          if (r.end <= minute) r,
    ];
    return [
      ...notes,
      if (over.isNotEmpty)
        spaced(
          Card(
            margin: EdgeInsets.zero,
            clipBehavior: Clip.antiAlias,
            child: ExpansionTile(
              shape: const Border(),
              collapsedShape: const Border(),
              leading: const Icon(Icons.history),
              title: Text('Earlier today (${over.length})'),
              childrenPadding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
              children: [for (final r in over) spaced(r.child)],
            ),
          ),
        ),
      for (final row in rows)
        if (!over.contains(row)) spaced(row.child),
    ];
  }

  /// What to know about the day before its rows: closed, no semester, in
  /// use without a booking, or too early to book.
  List<Widget> _dayNotes(LabState lab, DateTime day, {required bool isToday}) {
    final ahead = lab.settings.bookAheadDays;
    final outside = lab.semesterOn(day) == null;
    final closed = lab.closedReason(day);
    return [
      if (closed != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: _Note(
            title: closed,
            detail: 'No classes and no bookings this day.',
          ),
        )
      else if (outside)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: _Note(
            title: 'No semester on this day',
            detail: lab.semesters.isEmpty
                ? 'No weekly classes until an administrator adds a semester.'
                : 'No weekly classes. Bookings are still possible.',
          ),
        ),
      if (isToday && lab.inUseUnbooked)
        const Padding(
          padding: EdgeInsets.only(bottom: 10),
          child: _Note(
            title: 'In use now, not booked',
            detail:
                'Anyone may use the lab while it is free. A booking comes '
                'first.',
          ),
        ),
      if (!lab.isAdmin && LabTime.day(day).isAfter(lab.lastBookableDay))
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Hint(
            'Booking opens $ahead day${ahead == 1 ? '' : 's'} before the day.',
          ),
        ),
    ];
  }

  bool _isNow(LabState lab, DateTime day, int start, int end) {
    final minute = LabTime.minuteOf(lab.labNow);
    return LabTime.key(day) == LabTime.key(lab.labNow) &&
        start <= minute &&
        minute < end;
  }

  Iterable<_DayRow> _classRows(LabState lab, DateTime day) sync* {
    for (final entry in lab.classesOn(day)) {
      final start = TimetableCsv.minutesOf(entry.startTime) ?? 0;
      final end = TimetableCsv.minutesOf(entry.endTime) ?? 0;
      yield (
        start: start,
        end: end,
        child: ScheduleCard(
          entry: entry,
          isNow: _isNow(lab, day, start, end),
          preparationMinutes: lab.settings.preparationMinutes,
          onEdit: lab.isStaff ? () => _editClass(existing: entry) : null,
          onDelete: lab.isStaff ? () => _deleteClass(entry) : null,
          cancelReason: lab.cancelReason(day, entry),
          onCancelDay: lab.canCancelClass(entry) && !_isPast(lab, day, end)
              ? () => _cancelDay(day, entry)
              : null,
          onRestore: lab.canCancelClass(entry) && !_isPast(lab, day, end)
              ? () => runAction(
                  context,
                  lab.restoreClass(day, entry),
                  done: 'The class is back on.',
                )
              : null,
        ),
      );
    }
  }

  Iterable<_DayRow> _bookingRows(LabState lab, DateTime day) sync* {
    for (final booking in lab.bookingsOn(day)) {
      yield (
        start: booking.startMinute,
        end: booking.endMinute,
        child: _TimeRow(
          start: booking.startMinute,
          end: booking.endMinute,
          kind: AgendaKind.booking,
          isNow: _isNow(lab, day, booking.startMinute, booking.endMinute),
          title: booking.purpose,
          detail: 'Booked by ${booking.byName}',
          action: lab.canCancel(booking)
              ? IconButton(
                  onPressed: () => _cancel(booking),
                  icon: const Icon(Icons.close),
                  tooltip: 'Cancel booking',
                )
              : null,
        ),
      );
    }
  }

  /// The person's own bookings that somebody cancelled or gave away: a
  /// booking never just disappears.
  Iterable<_DayRow> _changedRows(LabState lab, DateTime day) sync* {
    for (final record in lab.bookingRecords) {
      final booking = record.booking;
      if (booking.date != LabTime.key(day) || booking.byId != lab.me?.id) {
        continue;
      }
      for (final change in record.changes) {
        if (change.kind == ChangeKind.split) continue;
        final what = change.kind == ChangeKind.moved
            ? 'Given to ${change.toName} by ${change.byName}'
            : 'Cancelled by ${change.byName}';
        final reason = change.reason.isEmpty ? '' : ': ${change.reason}';
        yield (
          start: change.start,
          end: change.end,
          child: _TimeRow(
            start: change.start,
            end: change.end,
            kind: AgendaKind.cancelled,
            title: booking.purpose,
            detail: '$what$reason.',
          ),
        );
      }
    }
  }

  /// Booking requests: their own for anyone, the open ones for an
  /// administrator.
  Iterable<_DayRow> _requestRows(LabState lab, DateTime day) sync* {
    for (final request in lab.requestsOn(day)) {
      final booking = request.booking;
      final mine = booking.byId == lab.me?.id;
      final waiting = request.isWaiting;
      if (request.state == RequestState.approved) continue;
      final open = lab.canApprove(request);
      if (!mine) {
        // One row for a whole line of people wanting the same time.
        if (!lab.isAdmin || !open || lab.linePosition(request) > 1) continue;
      }
      final behind = lab.isAdmin ? lab.waitingBehind(request) : 0;
      final asked = request.requestedAt;
      final detail = [
        if (!mine) booking.byName,
        if (!waiting)
          'Not approved'
        else if (!open)
          LabTime.moment(booking.date, booking.startMinute).isAfter(lab.now)
              ? 'Not booked: the time was taken'
              : 'Not answered in time, so not booked'
        else ...[
          if (asked != null) 'Asked ${LabTime.stamp(asked, lab.now)}',
          if (!mine && behind > 0) '$behind waiting behind',
        ],
      ].join(' · ');
      yield (
        start: booking.startMinute,
        end: booking.endMinute,
        child: _TimeRow(
          start: booking.startMinute,
          end: booking.endMinute,
          kind: waiting && open ? AgendaKind.request : AgendaKind.cancelled,
          title: booking.purpose,
          detail: detail,
          action: lab.isAdmin && waiting
              ? TextButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const BookingRequestsScreen(),
                    ),
                  ),
                  child: const Text('Review'),
                )
              : null,
        ),
      );
    }
  }

  Iterable<_DayRow> _freeRows(LabState lab, DateTime day) sync* {
    for (final free in lab.freeTimesOn(day)) {
      yield (
        start: free.start,
        end: free.end,
        child: _TimeRow(
          start: free.start,
          end: free.end,
          kind: AgendaKind.free,
          title: 'Free to book',
          action: Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilledButton.tonal(
              onPressed: () => _book(day, free),
              style: FilledButton.styleFrom(minimumSize: const Size(72, 44)),
              child: const Text('Book'),
            ),
          ),
        ),
      );
    }
  }
}

/// One line of the day list, with its times to sort by.
typedef _DayRow = ({int start, int end, Widget child});

/// Something to know that is neither booked nor bookable.
class _Note extends StatelessWidget {
  const _Note({required this.title, required this.detail});

  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: theme.colorScheme.primary.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline, color: theme.colorScheme.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(detail, style: AppTheme.label(context)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A booking or a free time.
class _TimeRow extends StatelessWidget {
  const _TimeRow({
    required this.start,
    required this.end,
    required this.kind,
    required this.title,
    this.detail,
    this.action,
    this.isNow = false,
  });

  final int start;
  final int end;
  final AgendaKind kind;
  final String title;
  final String? detail;
  final Widget? action;
  final bool isNow;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final faded = kind == AgendaKind.cancelled;
    return AgendaRow(
      start: start,
      end: end,
      kind: kind,
      isNow: isNow,
      trailing: action,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
              color: faded ? AppTheme.muted(context) : null,
              decoration: faded ? TextDecoration.lineThrough : null,
            ),
          ),
          if (detail case final text?)
            Text(text, style: AppTheme.label(context)),
        ],
      ),
    );
  }
}

/// One of the two big buttons on the Timetable file card.
class _FileTile extends StatelessWidget {
  const _FileTile({
    required this.icon,
    required this.title,
    required this.detail,
    required this.onTap,
  });

  final IconData icon;
  final String title, detail;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.primary;
    return Material(
      color: color.withValues(alpha: 0.07),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
          child: Column(
            children: [
              Icon(
                icon,
                size: 30,
                color: onTap == null ? theme.disabledColor : color,
              ),
              const SizedBox(height: 6),
              Text(
                title,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              Text(
                detail,
                textAlign: TextAlign.center,
                style: AppTheme.label(context),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
