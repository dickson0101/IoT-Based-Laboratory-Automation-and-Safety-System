import 'package:flutter/material.dart';

import '../logic/free_times.dart';
import '../logic/lab_time.dart';
import '../logic/timetable_csv.dart';
import '../models/lab_models.dart';
import '../state/lab_state.dart';
import '../theme/app_theme.dart';
import 'file_actions.dart';
import 'sideways_page.dart';

/// The week as a school timetable: days across, hours down, classes and
/// bookings as blocks. Tapping a day shows its details underneath; tapping a
/// block shows everything about it. On a wide screen (a phone held sideways)
/// the whole week fits; on a narrow one three days do, the rest a swipe away.
class WeekGrid extends StatefulWidget {
  const WeekGrid({
    super.key,
    required this.selected,
    required this.today,
    required this.onPick,
    this.onWholeWeek,
    this.onBookFree,
    this.allDays = false,
  });

  /// Shows what can still be booked as teal blocks; tapping one books it.
  /// Null: free times are not shown.
  final void Function(DateTime day, TimeRange range)? onBookFree;

  /// All seven days side by side, however narrow.
  final bool allDays;

  /// Lab days (UTC midnight of the wall date).
  final DateTime selected;
  final DateTime today;
  final ValueChanged<DateTime> onPick;

  /// Opens the whole week sideways; null hides the button.
  final VoidCallback? onWholeWeek;

  static const double _hourHeight = 76;
  static const double _timeWidth = 40;

  /// Days on screen at once on a narrow screen.
  static const int _daysShown = 3;

  /// From this width every day of the week fits.
  static const double wideWidth = 560;

  @override
  State<WeekGrid> createState() => _WeekGridState();
}

class _WeekGridState extends State<WeekGrid> {
  final _scroll = ScrollController();
  DateTime? _shownFor;
  double _columnWidth = 100;

  DateTime get selected => widget.selected;
  DateTime get today => widget.today;
  ValueChanged<DateTime> get onPick => widget.onPick;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// The chosen day in the middle of the three, when it changes.
  void _follow() {
    if (_shownFor == selected) return;
    _shownFor = selected;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      final index = selected.weekday - 1;
      final target = ((index - 1) * _columnWidth).clamp(
        0.0,
        _scroll.position.maxScrollExtent,
      );
      _scroll.animateTo(
        target,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    });
  }

  Future<void> _jump(BuildContext context) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime(selected.year, selected.month, selected.day),
      firstDate: DateTime(today.year - 1),
      lastDate: DateTime(today.year + 2),
    );
    if (picked != null) {
      onPick(DateTime.utc(picked.year, picked.month, picked.day));
    }
  }

  @override
  Widget build(BuildContext context) {
    final lab = LabScope.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final monday = selected.subtract(Duration(days: selected.weekday - 1));
    final days = [for (var i = 0; i < 7; i++) monday.add(Duration(days: i))];

    // Every block of the week, to size the hours around them.
    final blocks = <int, List<_Block>>{};
    var first = lab.settings.openFromMinute;
    var last = lab.settings.openToMinute;
    for (var i = 0; i < 7; i++) {
      final day = days[i];
      final list = <_Block>[];
      for (final e in lab.classesOn(day)) {
        final start = TimetableCsv.minutesOf(e.startTime);
        final end = TimetableCsv.minutesOf(e.endTime);
        if (start == null || end == null || end <= start) continue;
        final reason = lab.cancelReason(day, e);
        final code = e.code ?? '';
        list.add(
          _Block(
            start,
            end,
            e.shortName,
            reason == null ? _Kind.lesson : _Kind.cancelled,
            day: day,
            heading: e.subject,
            name: e.shortName == e.subject ? null : e.subject,
            lines: [
              if (code.isNotEmpty && code != e.subject) 'Course code: $code',
              if (e.lecturer.isNotEmpty) 'Lecturer: ${e.lecturer}',
              if (e.room.isNotEmpty) 'Room: ${e.room}',
              if (e.enrolled case final n? when n > 0) '$n students',
              if (lab.semesterOn(day) case final s?)
                e.weeks == WeekPattern.every
                    ? 'Every week in ${s.name}'
                    : '${e.weeks.label} in ${s.name}: this is week '
                          '${s.weekOf(day)}',
              if (reason != null)
                'Cancelled this day${reason.isEmpty ? '' : ': $reason'}',
            ],
          ),
        );
      }
      for (final b in lab.bookingsOn(day)) {
        list.add(
          _Block(
            b.startMinute,
            b.endMinute,
            b.purpose,
            _Kind.booking,
            day: day,
            heading: b.purpose,
            lines: ['Booked by ${b.byName}'],
          ),
        );
      }
      if (widget.onBookFree case final book?) {
        for (final free in lab.freeTimesOn(day)) {
          list.add(
            _Block(
              free.start,
              free.end,
              'Free',
              _Kind.free,
              day: day,
              heading: 'Free',
              onTap: () => book(day, free),
            ),
          );
        }
      }
      for (final r in lab.requestsOn(day)) {
        // Only while it can still be approved: once its time has started
        // (or gone to someone else) it is not a booking any more.
        if (!lab.canApprove(r)) continue;
        final b = r.booking;
        list.add(
          _Block(
            b.startMinute,
            b.endMinute,
            'Asked',
            _Kind.request,
            day: day,
            heading: b.purpose,
            lines: ['Asked by ${b.byName}', 'Waiting for an administrator'],
          ),
        );
      }
      for (final b in list) {
        if (b.start < first) first = b.start;
        if (b.end > last) last = b.end;
      }
      blocks[i] = list;
    }
    final from = (first ~/ 60) * 60;
    final to = ((last + 59) ~/ 60) * 60;
    final hours = (to - from) ~/ 60;
    final nowMinute = LabTime.minuteOf(lab.labNow);
    _follow();

    return ColoredBox(
      color: scheme.surface,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 12),
        child: Column(
          children: [
            Row(
              children: [
                IconButton(
                  onPressed: () =>
                      onPick(selected.subtract(const Duration(days: 7))),
                  icon: const Icon(Icons.chevron_left),
                  tooltip: 'Previous week',
                ),
                Expanded(
                  child: TextButton(
                    onPressed: () => _jump(context),
                    child: Text(
                      '${LabTime.date(monday)} to ${LabTime.date(days.last)}',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
                if (selected != today)
                  IconButton(
                    onPressed: () => onPick(today),
                    icon: const Icon(Icons.today_outlined),
                    tooltip: 'Today',
                  ),
                if (widget.onWholeWeek != null)
                  IconButton(
                    onPressed: widget.onWholeWeek,
                    icon: const Icon(Icons.screen_rotation_outlined),
                    tooltip: 'Whole week, sideways',
                  ),
                IconButton(
                  onPressed: () =>
                      onPick(selected.add(const Duration(days: 7))),
                  icon: const Icon(Icons.chevron_right),
                  tooltip: 'Next week',
                ),
              ],
            ),
            LayoutBuilder(
              builder: (context, c) {
                final shown = widget.allDays || c.maxWidth >= WeekGrid.wideWidth
                    ? 7
                    : WeekGrid._daysShown;
                _columnWidth = (c.maxWidth - WeekGrid._timeWidth) / shown;
                const headHeight = 54.0;
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: WeekGrid._timeWidth,
                      height: headHeight + 4 + hours * WeekGrid._hourHeight,
                      child: Stack(
                        children: [
                          for (var h = 0; h < hours; h++)
                            Positioned(
                              top:
                                  headHeight + 4 + h * WeekGrid._hourHeight - 1,
                              left: 0,
                              right: 4,
                              child: Text(
                                '${(from ~/ 60) + h}:00',
                                textAlign: TextAlign.right,
                                style: AppTheme.label(context)
                                    .copyWith(fontSize: 12),
                              ),
                            ),
                          // "Now" beside the red line, when this week is shown.
                          if (days.contains(today) &&
                              nowMinute >= from &&
                              nowMinute <= from + hours * 60)
                            Positioned(
                              top:
                                  headHeight +
                                  4 +
                                  (nowMinute - from) /
                                      60 *
                                      WeekGrid._hourHeight -
                                  9,
                              left: 0,
                              right: 2,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFE0533D),
                                  borderRadius: BorderRadius.circular(99),
                                ),
                                child: const Text(
                                  'Now',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: SingleChildScrollView(
                        controller: _scroll,
                        scrollDirection: Axis.horizontal,
                        child: SizedBox(
                          width: _columnWidth * 7,
                          child: Column(
                            children: [
                              SizedBox(
                                height: headHeight,
                                child: Row(
                                  children: [
                                    for (final day in days)
                                      SizedBox(
                                        width: _columnWidth,
                                        child: _DayHead(
                                          day: day,
                                          chosen: day == selected,
                                          isToday: day == today,
                                          onTap: () => onPick(day),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 4),
                              SizedBox(
                                height: hours * WeekGrid._hourHeight,
                                child: Row(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    for (var i = 0; i < 7; i++)
                                      SizedBox(
                                        width: _columnWidth,
                                        child: _DayColumn(
                                          closed: lab.closedReason(days[i]),
                                          blocks: blocks[i]!,
                                          from: from,
                                          hours: hours,
                                          hourHeight: WeekGrid._hourHeight,
                                          chosen: days[i] == selected,
                                          nowMinute: days[i] == today
                                              ? nowMinute
                                              : null,
                                          onTap: () => onPick(days[i]),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 14,
              runSpacing: 4,
              alignment: WrapAlignment.center,
              children: [
                _Key(color: scheme.primaryContainer, text: 'Class'),
                _Key(color: scheme.tertiaryContainer, text: 'Booked'),
                _Key(color: AppTheme.raised(context), text: 'Cancelled'),
                _Key(color: scheme.surface, text: 'Waiting', outlined: true),
                if (widget.onBookFree != null)
                  const _Key(color: _freeFill, text: 'Free: tap to book'),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

enum _Kind { lesson, booking, request, cancelled, free }

/// What can still be booked: teal, so it stands out from everything taken.
const _freeFill = Color(0xFFD5F2EF);
const _freeInk = Color(0xFF00695C);

/// Where each block goes across its day: (block, left, width) as parts of
/// the column. Classes keep the whole width; a booking at the same time as
/// a class (made before the class was added) sits on top of it, on the
/// right, so both stay readable. Drawn in this order.
List<(_Block, double, double)> _layers(List<_Block> blocks) {
  bool under(_Block b) =>
      b.kind == _Kind.lesson ||
      b.kind == _Kind.cancelled ||
      b.kind == _Kind.free;
  final classes = [
    for (final b in blocks)
      if (b.kind == _Kind.lesson || b.kind == _Kind.cancelled) b,
  ];
  return [
    for (final b in blocks)
      if (under(b)) (b, 0.0, 1.0),
    for (final b in blocks)
      if (!under(b))
        classes.any((c) => c.start < b.end && b.start < c.end)
            ? (b, 0.42, 0.58)
            : (b, 0.0, 1.0),
  ];
}

class _Block {
  const _Block(
    this.start,
    this.end,
    this.title,
    this.kind, {
    required this.day,
    required this.heading,
    this.name,
    this.lines = const [],
    this.onTap,
  });

  /// Instead of the details (a free time: book it).
  final VoidCallback? onTap;

  final int start, end;

  /// What fits in the block.
  final String title;

  /// The course name under its code, as much as the block has room for.
  final String? name;
  final _Kind kind;
  final DateTime day;

  /// The full name, and the rest, for the details.
  final String heading;
  final List<String> lines;
}

/// Everything about one block, from the bottom of the screen.
Future<void> _showDetails(BuildContext context, _Block b) {
  final theme = Theme.of(context);
  final (IconData icon, String kind) = switch (b.kind) {
    _Kind.lesson => (Icons.school_outlined, 'Class'),
    _Kind.cancelled => (Icons.event_busy_outlined, 'Class, cancelled'),
    _Kind.booking => (Icons.event_available_outlined, 'Booking'),
    _Kind.request => (Icons.hourglass_empty, 'Booking request'),
    _Kind.free => (Icons.event_available_outlined, 'Free'),
  };
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Text(kind, style: AppTheme.label(sheetContext)),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              b.heading,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '${LabTime.weekdays[b.day.weekday - 1]}, ${LabTime.date(b.day)}, '
              '${LabTime.span(b.start, b.end)}',
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 10),
            for (final line in b.lines)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(line, style: theme.textTheme.bodyLarge),
              ),
          ],
        ),
      ),
    ),
  );
}

class _DayHead extends StatelessWidget {
  const _DayHead({
    required this.day,
    required this.chosen,
    required this.isToday,
    required this.onTap,
  });

  final DateTime day;
  final bool chosen, isToday;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ink = chosen ? scheme.onPrimary : scheme.onSurface;
    return Semantics(
      button: true,
      selected: chosen,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
        child: Container(
          height: 50,
          margin: const EdgeInsets.symmetric(horizontal: 1),
          decoration: BoxDecoration(
            color: chosen ? scheme.primary : null,
            borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  LabTime.weekdayShort[day.weekday - 1],
                  style: TextStyle(color: ink, fontSize: 13),
                ),
                Text(
                  '${day.day}',
                  style: TextStyle(
                    color: ink,
                    fontSize: 17,
                    fontWeight: isToday ? FontWeight.w900 : FontWeight.w600,
                    decoration: isToday ? TextDecoration.underline : null,
                    decorationColor: ink,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DayColumn extends StatelessWidget {
  const _DayColumn({
    this.closed,
    required this.blocks,
    required this.from,
    required this.hours,
    required this.hourHeight,
    required this.chosen,
    required this.nowMinute,
    required this.onTap,
  });

  final List<_Block> blocks;
  final int from, hours;
  final double hourHeight;
  final bool chosen;
  final int? nowMinute;

  /// Why the lab is closed this day, shown across the column.
  final String? closed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final line = AppTheme.line(context);
    double y(int minute) => (minute - from) / 60 * hourHeight;
    final now = nowMinute;
    // Blocks at the same time (a booking made before a class was added)
    // sit side by side instead of on top of each other.
    final placed = _layers(blocks);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 1),
        decoration: BoxDecoration(
          color: chosen ? scheme.primary.withValues(alpha: 0.07) : null,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            if (closed case final why?)
              Positioned.fill(
                child: Container(
                  color: const Color(0xFFB26A00).withValues(alpha: 0.08),
                  padding: const EdgeInsets.only(top: 8),
                  alignment: Alignment.topCenter,
                  child: Text(
                    why,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Color(0xFFB26A00),
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                    ),
                  ),
                ),
              ),
            for (var h = 1; h < hours; h++)
              Positioned(
                top: h * hourHeight,
                left: 0,
                right: 0,
                child: Container(height: 1, color: line),
              ),
            for (final (b, left, part) in placed)
              Positioned.fill(
                child: LayoutBuilder(
                  builder: (context, box) {
                    final w = box.maxWidth - 2;
                    return Stack(
                      children: [
                        Positioned(
                          top: y(b.start) + 1,
                          left: 1 + left * w,
                          width: part * w,
                          height: (y(b.end) - y(b.start) - 2).clamp(
                            14,
                            double.infinity,
                          ),
                          child: Semantics(
                            button: true,
                            label: '${b.heading}, details',
                            child: GestureDetector(
                              onTap: b.onTap ?? () => _showDetails(context, b),
                              // On top of a class: a white edge sets it apart.
                              child: left > 0
                                  ? DecoratedBox(
                                      position: DecorationPosition.foreground,
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(
                                          color: scheme.surface,
                                          width: 2,
                                        ),
                                      ),
                                      child: _BlockView(block: b),
                                    )
                                  : _BlockView(block: b),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            if (now != null && now >= from && now <= from + hours * 60)
              Positioned(
                top: y(now) - 1,
                left: 0,
                right: 0,
                child: Container(height: 2, color: const Color(0xFFE0533D)),
              ),
          ],
        ),
      ),
    );
  }
}

class _BlockView extends StatelessWidget {
  const _BlockView({required this.block});

  final _Block block;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (Color fill, Color ink, Border? border) = switch (block.kind) {
      _Kind.lesson => (
        scheme.primaryContainer,
        scheme.onPrimaryContainer,
        null,
      ),
      _Kind.booking => (
        scheme.tertiaryContainer,
        scheme.onTertiaryContainer,
        null,
      ),
      _Kind.request => (
        scheme.surface,
        scheme.onSurface,
        Border.all(color: scheme.outline),
      ),
      _Kind.cancelled => (
        AppTheme.raised(context),
        AppTheme.muted(context),
        null,
      ),
      _Kind.free => (
        _freeFill,
        _freeInk,
        Border.all(color: _freeInk.withValues(alpha: 0.5)),
      ),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
      decoration: BoxDecoration(
        color: fill,
        border: border,
        borderRadius: BorderRadius.circular(5),
      ),
      // A short block at large text shows what fits and cuts the rest.
      child: LayoutBuilder(
        builder: (context, box) => ClipRect(
          child: SingleChildScrollView(
            physics: const NeverScrollableScrollPhysics(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  block.title,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: ink,
                    fontSize: 14,
                    height: 1.15,
                    fontWeight: FontWeight.w700,
                    decoration: block.kind == _Kind.cancelled
                        ? TextDecoration.lineThrough
                        : null,
                  ),
                ),
                if (block.name case final name?)
                  if (_nameLines(context, box.maxHeight) case final lines
                      when lines > 0)
                    Text(
                      name,
                      maxLines: lines,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: ink, fontSize: 12, height: 1.2),
                    ),
                if (block.end - block.start >= 45)
                  Text(
                    LabTime.span(block.start, block.end),
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: ink, fontSize: 11),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Lines left for the name once the code and the time have theirs, so a
  /// short class still shows when it is.
  int _nameLines(BuildContext context, double height) {
    final text = MediaQuery.textScalerOf(context);
    final left = height - text.scale(14) * 1.15 - text.scale(11) * 1.35;
    return (left / (text.scale(12) * 1.2)).floor().clamp(0, 4);
  }
}

class _Key extends StatelessWidget {
  const _Key({required this.color, required this.text, this.outlined = false});

  final Color color;
  final String text;
  final bool outlined;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 14,
          height: 14,
          decoration: BoxDecoration(
            color: color,
            border: outlined
                ? Border.all(color: Theme.of(context).colorScheme.outline)
                : null,
            borderRadius: BorderRadius.circular(3),
          ),
        ),
        const SizedBox(width: 6),
        Flexible(child: Text(text, style: AppTheme.label(context))),
      ],
    );
  }
}

/// The whole week, with the phone sideways. Picking a day goes back to it.
class WholeWeekPage extends StatefulWidget {
  const WholeWeekPage({super.key, required this.selected});

  final DateTime selected;

  @override
  State<WholeWeekPage> createState() => _WholeWeekPageState();
}

class _WholeWeekPageState extends State<WholeWeekPage> with SidewaysPage {
  late DateTime _selected = widget.selected;
  final _picture = GlobalKey();

  /// The week as a picture, sharp enough to print or put on a slide.
  Future<void> _download() async {
    final messenger = ScaffoldMessenger.of(context);
    final monday = _selected.subtract(Duration(days: _selected.weekday - 1));
    final png = await pictureOf(_picture, sharpness: 2.5);
    if (png == null) return;
    await saveFileAs(
      messenger,
      title: 'Save timetable',
      name: 'timetable-week-of-${LabTime.key(monday)}.png',
      bytes: png,
      type: 'image/png',
      failed: 'Could not save the picture.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final lab = LabScope.of(context);
    return PopScope<DateTime>(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) Navigator.of(context).pop(_selected);
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('The whole week'),
          toolbarHeight: 44,
          actions: [
            TextButton.icon(
              onPressed: _download,
              icon: const Icon(Icons.download_outlined),
              label: const Text('Download'),
            ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: ListView(
            children: [
              RepaintBoundary(
                key: _picture,
                child: ColoredBox(
                  color: Theme.of(context).colorScheme.surface,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Says whose timetable it is, on the saved picture too.
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                        child: Text(
                          [
                            lab.settings.title,
                            ?lab.semesterOn(_selected)?.name,
                          ].join(' · '),
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                      ),
                      WeekGrid(
                        selected: _selected,
                        today: LabTime.day(lab.labNow),
                        onPick: (day) => setState(() => _selected = day),
                        allDays: true,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
