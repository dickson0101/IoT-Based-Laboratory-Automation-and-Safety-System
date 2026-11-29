import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../data/groq_client.dart';
import '../data/timetable_photo_reader.dart';

import '../logic/booking_policy.dart';
import '../logic/free_times.dart';
import '../logic/lab_time.dart';
import '../logic/timetable_csv.dart';
import '../logic/timetable_photo.dart';
import '../models/booking.dart';
import '../models/lab_models.dart';
import '../state/lab_state.dart';
import '../theme/app_theme.dart';
import '../widgets/action_feedback.dart';
import '../widgets/schedule_card.dart';
import '../widgets/ui_kit.dart';
import '../widgets/week_grid.dart';
import 'booking_change_sheets.dart';
import 'booking_requests_screen.dart';
import 'class_form_sheet.dart';
import 'photo_import_screen.dart';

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

  Future<void> _editClass({ScheduleEntry? existing}) async {
    final lab = LabScope.of(context);
    final weekday = _day(lab).weekday - 1;
    final picked = await showModalBottomSheet<(int, ScheduleEntry)>(
      context: context,
      isScrollControlled: true,
      builder: (_) => ClassFormSheet(weekday: weekday, existing: existing),
    );
    if (picked == null || !mounted) return;
    final (day, result) = picked;
    final clear = await _confirmOverBookings(lab, {
      day: [result],
    });
    if (!clear || !mounted) return;
    await runAction(
      context,
      existing != null && day != weekday
          ? lab.moveClass(weekday, day, result)
          : lab.putClass(day, result),
      done: existing == null
          ? '"${result.subject}" added every ${LabTime.weekdays[day]}.'
          : '"${result.subject}" saved, every ${LabTime.weekdays[day]}.',
    );
  }

  Future<void> _deleteClass(ScheduleEntry entry) async {
    final lab = LabScope.of(context);
    final weekday = _day(lab).weekday - 1;
    final yes = await confirmAction(
      context,
      title: 'Delete class?',
      message:
          'This removes "${entry.subject}" from every '
          '${LabTime.weekdays[weekday]}.',
      action: 'Delete',
    );
    if (!yes || !mounted) return;
    await runAction(context, lab.removeClass(weekday, entry.id));
  }

  /// Whether to save classes that sit on top of somebody's booking.
  Future<bool> _confirmOverBookings(
    LabState lab,
    Map<int, List<ScheduleEntry>> classes,
  ) async {
    final under = lab.bookingsUnder(classes);
    if (under.isEmpty) return true;
    final lines = [
      for (final b in under.take(5))
        '${LabTime.date(b.day)}, ${LabTime.clock(b.startMinute)} to '
            '${LabTime.clock(b.endMinute)}: ${b.byName}',
      if (under.length > 5) 'and ${under.length - 5} more',
    ];
    return confirmAction(
      context,
      title: 'Booked already',
      message:
          '${lines.join('\n')}\n\nThe class would take that time, and the '
          'app tells nobody. Cancel those bookings with a reason, or tell '
          'the people yourself.',
      action: 'Save anyway',
    );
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

  Future<void> _give(Booking booking) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => GiveBookingSheet(booking: booking),
    );
  }

  Future<void> _book(DateTime day, TimeRange range) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _BookingSheet(day: day, range: range),
    );
  }

  /// Reads a CSV file, shows what it found, and replaces or adds to the
  /// timetable only once the person confirms.
  Future<void> _importCsv() async {
    final lab = LabScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final TimetableImport result;
    try {
      final file = await FilePicker.pickFile(
        dialogTitle: 'Choose a timetable CSV file',
        type: FileType.custom,
        allowedExtensions: const ['csv'],
      );
      if (file == null) return;
      final text = utf8.decode(await file.readAsBytes(), allowMalformed: true);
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
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Take a photo'),
              subtitle: const Text('Straight on, the whole timetable in view'),
              onTap: () => Navigator.of(sheetContext).pop(ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Choose a picture or screenshot'),
              onTap: () => Navigator.of(sheetContext).pop(ImageSource.gallery),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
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

    final navigator = Navigator.of(context);
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const PopScope(
        canPop: false,
        child: AlertDialog(
          content: Row(
            children: [
              CircularProgressIndicator(),
              SizedBox(width: 20),
              Expanded(child: Text('Reading the timetable…')),
            ],
          ),
        ),
      ),
    );
    PhotoTimetable? found;
    String? failure;
    try {
      found = await readTimetablePhoto(picture.path);
    } on GroqException catch (error) {
      failure = error.message;
    } catch (error) {
      debugPrint('Photo not read: $error');
      failure = 'The photo could not be read. Try again.';
    }
    navigator.pop();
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
    final rows = await navigator.push<List<List<String>>>(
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

  /// What was read, then Replace, Add or Cancel; nothing changes before.
  Future<void> _confirmImport(
    TimetableImport result, {
    required String what,
  }) async {
    final lab = LabScope.of(context);
    final dayCount = result.schedule.keys.length;
    final choice = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          result.count == 0
              ? 'No classes found'
              : '${result.count} classes on $dayCount '
                    'day${dayCount == 1 ? '' : 's'}',
        ),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (result.count > 0)
              Text(
                'Replace the whole timetable with this $what, or add these '
                'classes to the ones already there?',
              ),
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
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          if (result.count > 0) ...[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop('add'),
              child: const Text('Add'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size(88, 48)),
              onPressed: () => Navigator.of(dialogContext).pop('replace'),
              child: const Text('Replace'),
            ),
          ],
        ],
      ),
    );
    if (choice == null || !mounted) return;
    final clear = await _confirmOverBookings(lab, result.schedule);
    if (!clear || !mounted) return;
    await runAction(
      context,
      lab.importClasses(result.schedule, replace: choice == 'replace'),
      done: '${result.count} classes imported.',
    );
  }

  Future<void> _saveCsv(String fileName, String text) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await FilePicker.saveFile(
        dialogTitle: 'Save timetable',
        fileName: fileName,
        bytes: utf8.encode(text),
        mimeType: 'text/csv',
      );
    } catch (error) {
      debugPrint('CSV not saved: $error');
      showMessage(messenger, 'Could not save the file.');
    }
  }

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
            if (loaded) _nowLine(lab),
            WeekGrid(
              selected: day,
              today: LabTime.day(lab.labNow),
              onPick: (value) => _pick(lab, value),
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
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        FilledButton.tonalIcon(
                          onPressed: loaded ? _importPhoto : null,
                          icon: const Icon(Icons.document_scanner_outlined),
                          label: const Text('Import from photo'),
                        ),
                        OutlinedButton.icon(
                          onPressed: loaded ? _importCsv : null,
                          icon: const Icon(Icons.upload_file_outlined),
                          label: const Text('Import CSV'),
                        ),
                        OutlinedButton.icon(
                          onPressed: () => _saveCsv(
                            'timetable.csv',
                            TimetableCsv.export(lab.schedule),
                          ),
                          icon: const Icon(Icons.download_outlined),
                          label: const Text('Export CSV'),
                        ),
                        OutlinedButton.icon(
                          onPressed: () => _saveCsv(
                            'timetable-template.csv',
                            TimetableCsv.template(),
                          ),
                          icon: const Icon(Icons.description_outlined),
                          label: const Text('CSV template'),
                        ),
                      ],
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
    final free = lab.freeTimesOn(today);
    final next = free.isEmpty ? null : free.first;
    final freeNow = busy == null && next != null && next.start <= minute + 30;

    final (String title, String detail) = busy != null
        ? (
            'In use now',
            '$busy until ${LabTime.clock(until!)}'
                '${next == null ? '' : '. Free from ${LabTime.clock(next.start)}'}',
          )
        : freeNow
        ? ('Free now', 'Until ${LabTime.clock(next.end)}')
        : next != null
        ? (
            'Free later',
            'From ${LabTime.clock(next.start)} to ${LabTime.clock(next.end)}',
          )
        : ('No free time left today', 'Look at the other days below');
    final dark = Theme.of(context).brightness == Brightness.dark;
    final (Color fill, Color ink) = freeNow
        ? (dark
              ? (const Color(0xFF173A28), const Color(0xFF8FE0AE))
              : (const Color(0xFFE4F5EA), const Color(0xFF0F5C31)))
        : (dark
              ? (const Color(0xFF3A2E10), const Color(0xFFFFD27A))
              : (const Color(0xFFFFF4D6), const Color(0xFF6B4A00)));

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: Material(
        color: fill,
        borderRadius: BorderRadius.circular(AppTheme.radius),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
          child: Row(
            children: [
              Icon(
                freeNow ? Icons.event_available : Icons.schedule,
                color: ink,
                size: 32,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        color: ink,
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(detail, style: TextStyle(color: ink, fontSize: 15)),
                  ],
                ),
              ),
              if (next != null)
                FilledButton(
                  // The theme's buttons fill the width; this one sits in a row.
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(88, 48),
                  ),
                  onPressed: () => _book(today, next),
                  child: const Text('Book'),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// "1 Sep to 20 Dec 2026", or null with no dates.
  String? _semesterText(LabState lab) {
    final from = lab.settings.semesterFrom;
    final to = lab.settings.semesterTo;
    if (from == null && to == null) return null;
    String show(String key) => LabTime.date(DateTime.parse('${key}T00:00:00Z'));
    return 'Semester ${from == null ? '' : show(from)} to '
        '${to == null ? '' : show(to)}. No classes this day.';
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
    final now = lab.labNow;
    final minute = LabTime.minuteOf(now);
    final isToday = LabTime.key(day) == LabTime.key(now);
    bool isNow(int start, int end) =>
        isToday && start <= minute && minute < end;

    final rows = <({int start, Widget child})>[];
    for (final entry in lab.classesOn(day)) {
      final start = TimetableCsv.minutesOf(entry.startTime) ?? 0;
      final end = TimetableCsv.minutesOf(entry.endTime) ?? 0;
      rows.add((
        start: start,
        child: ScheduleCard(
          entry: entry,
          isNow: isNow(start, end),
          preparationMinutes: lab.settings.preparationMinutes,
          onEdit: lab.isStaff ? () => _editClass(existing: entry) : null,
          onDelete: lab.isStaff ? () => _deleteClass(entry) : null,
          cancelReason: lab.cancelReason(day, entry),
          onCancelDay: lab.isStaff && !_isPast(lab, day, end)
              ? () => _cancelDay(day, entry)
              : null,
          onRestore: lab.isStaff && !_isPast(lab, day, end)
              ? () => runAction(
                  context,
                  lab.restoreClass(day, entry),
                  done: 'The class is back on.',
                )
              : null,
        ),
      ));
    }
    for (final booking in lab.bookingsOn(day)) {
      rows.add((
        start: booking.startMinute,
        child: _TimeRow(
          start: booking.startMinute,
          end: booking.endMinute,
          title: booking.purpose,
          detail: [
            'Booked by ${booking.byName}'
                '${isNow(booking.startMinute, booking.endMinute) ? ', now' : ''}',
            ?_attendanceNote(lab, booking),
          ].join('. '),
          action: lab.canCancel(booking) || lab.canGive(booking)
              // Stacked, so the purpose keeps the width.
              ? Column(
                  children: [
                    if (lab.canGive(booking))
                      IconButton(
                        onPressed: () => _give(booking),
                        icon: const Icon(Icons.swap_horiz),
                        tooltip: 'Give to a lecturer',
                      ),
                    if (lab.canCancel(booking))
                      IconButton(
                        onPressed: () => _cancel(booking),
                        icon: const Icon(Icons.close),
                        tooltip: 'Cancel booking',
                      ),
                  ],
                )
              : null,
        ),
      ));
    }
    // A person's own booking never just disappears.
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
        rows.add((
          start: change.start,
          child: _TimeRow(
            start: change.start,
            end: change.end,
            title: booking.purpose,
            detail: '$what$reason. Those hours do not count against you.',
          ),
        ));
      }
      final stillListed = lab.bookingsOn(day).any((b) => b.id == booking.id);
      if (!stillListed && lab.outcomeOf(record) == BookingOutcome.noShow) {
        rows.add((
          start: booking.startMinute,
          child: _TimeRow(
            start: booking.startMinute,
            end: booking.endMinute,
            title: booking.purpose,
            detail: record.excusedBy == null
                ? 'No-show. The time went to someone else.'
                : 'No-show, excused.',
          ),
        ));
      }
    }
    for (final request in lab.requestsOn(day)) {
      final booking = request.booking;
      final mine = booking.byId == lab.me?.id;
      final waiting = request.isWaiting;
      // An administrator has the open ones; anyone has their own.
      if (request.state == RequestState.approved) continue;
      final open = lab.canApprove(request);
      if (!mine) {
        // One row for a whole line of people wanting the same time.
        if (!lab.isAdmin || !open || lab.linePosition(request) > 1) continue;
      }
      final behind = lab.isAdmin ? lab.waitingBehind(request) : 0;
      final asked = request.requestedAt;
      final detail = !waiting
          ? 'Not approved'
          : !open
          ? 'Not booked: the time was taken or has already started.'
          : [
              'Waiting for approval',
              if (asked != null) ', asked ${LabTime.stamp(asked, lab.now)}',
              '. ',
              if (!mine && behind > 0)
                '$behind waiting behind.'
              else
                'For the same time, whoever asked first goes first.',
            ].join();
      rows.add((
        start: booking.startMinute,
        child: _TimeRow(
          start: booking.startMinute,
          end: booking.endMinute,
          title: booking.purpose,
          detail: mine ? detail : '${booking.byName}. $detail',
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
      ));
    }
    for (final free in lab.freeTimesOn(day)) {
      rows.add((
        start: free.start,
        child: _TimeRow(
          start: free.start,
          end: free.end,
          title: 'Free',
          action: TextButton(
            onPressed: () => _book(day, free),
            child: const Text('Book'),
          ),
        ),
      ));
    }
    final notes = <String>[];
    final me = lab.me;
    final until = me == null || me.role.isAdmin
        ? null
        : lab.approvalNeededUntil(me.id);
    if (until != null) {
      notes.add(
        'After ${BookingPolicy.noShowLimit} no-shows, every booking of '
        'yours needs approval until '
        '${LabTime.date(LabTime.wall(until))}.',
      );
    }
    if (!lab.isAdmin && LabTime.day(day).isAfter(lab.lastBookableDay)) {
      notes.add(
        'Booking opens ${BookingPolicy.daysAhead} days before the day.',
      );
    }
    final outside = !lab.settings.inSemester(LabTime.key(day));
    final top = [
      if (outside)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: _Note(
            title: 'Outside the semester',
            detail: _semesterText(lab) ?? '',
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
      for (final note in notes)
        Padding(padding: const EdgeInsets.only(bottom: 10), child: Hint(note)),
    ];
    if (rows.isEmpty) {
      return [
        ...top,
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
    return [
      ...top,
      for (final row in rows)
        Padding(padding: const EdgeInsets.only(bottom: 10), child: row.child),
    ];
  }

  /// Late, held or let go, for a booking in the list.
  String? _attendanceNote(LabState lab, Booking booking) {
    if (lab.policy.cameLate(booking)) return 'Arrived late';
    final at = lab.policy.releasedAt(booking);
    if (at == null) return null;
    if (lab.hasEnded(booking)) return 'Nobody came';
    if (lab.now.isBefore(at)) {
      final wall = LabTime.wall(at);
      return 'Not arrived yet. Held until '
          '${LabTime.clock(LabTime.minuteOf(wall))}';
    }
    if (booking.byId == lab.me?.id) {
      return 'Not arrived. It stays yours until someone books the rest';
    }
    return lab.canTakeOver(booking)
        ? 'Nobody came, so the rest can be booked'
        : 'Not arrived';
  }
}

/// Something to know that is neither booked nor bookable.
class _Note extends StatelessWidget {
  const _Note({required this.title, required this.detail});

  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleSmall),
            Hint(detail),
          ],
        ),
      ),
    );
  }
}

/// The whole week at once, so no day has to be scrolled to.
/// A booking or a free time.
class _TimeRow extends StatelessWidget {
  const _TimeRow({
    required this.start,
    required this.end,
    required this.title,
    this.detail,
    this.action,
  });

  final int start;
  final int end;
  final String title;
  final String? detail;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: Theme.of(context).textTheme.titleSmall),
                  Hint('${LabTime.clock(start)} to ${LabTime.clock(end)}'),
                  if (detail case final text?) Hint(text),
                ],
              ),
            ),
            ?action,
          ],
        ),
      ),
    );
  }
}

/// Books part of one free time.
class _BookingSheet extends StatefulWidget {
  const _BookingSheet({required this.day, required this.range});

  final DateTime day;
  final TimeRange range;

  @override
  State<_BookingSheet> createState() => _BookingSheetState();
}

class _BookingSheetState extends State<_BookingSheet> {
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
    final me = lab.me;
    final punished =
        asks && me != null && lab.approvalNeededUntil(me.id) != null;
    final why = punished
        ? 'After ${BookingPolicy.noShowLimit} no-shows'
        : 'Over your $limit for that day, so';

    return SheetBody(
      title: 'Book ${LabTime.date(widget.day)}',
      children: [
        DropdownButtonFormField<int>(
          initialValue: _start,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'From'),
          items: [
            for (final m in startChoices(widget.range))
              DropdownMenuItem(value: m, child: Text(LabTime.clock(m))),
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
              DropdownMenuItem(value: m, child: Text(LabTime.clock(m))),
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
