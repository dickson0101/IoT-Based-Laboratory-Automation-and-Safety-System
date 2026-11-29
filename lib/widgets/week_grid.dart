import 'package:flutter/material.dart';

import '../logic/lab_time.dart';
import '../logic/timetable_csv.dart';
import '../state/lab_state.dart';
import '../theme/app_theme.dart';

/// The week as a school timetable: days across, hours down, classes and
/// bookings as blocks. Tapping a day shows its details underneath.
class WeekGrid extends StatelessWidget {
  const WeekGrid({
    super.key,
    required this.selected,
    required this.today,
    required this.onPick,
  });

  /// Lab days (UTC midnight of the wall date).
  final DateTime selected;
  final DateTime today;
  final ValueChanged<DateTime> onPick;

  static const double _hourHeight = 44;
  static const double _timeWidth = 38;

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
        list.add(
          _Block(
            start,
            end,
            e.shortName,
            lab.cancelReason(day, e) == null ? _Kind.lesson : _Kind.cancelled,
          ),
        );
      }
      for (final b in lab.bookingsOn(day)) {
        list.add(_Block(b.startMinute, b.endMinute, 'Booked', _Kind.booking));
      }
      for (final r in lab.requestsOn(day)) {
        if (!r.isWaiting) continue;
        final b = r.booking;
        list.add(_Block(b.startMinute, b.endMinute, 'Asked', _Kind.request));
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
                IconButton(
                  onPressed: () =>
                      onPick(selected.add(const Duration(days: 7))),
                  icon: const Icon(Icons.chevron_right),
                  tooltip: 'Next week',
                ),
              ],
            ),
            // Day names.
            Row(
              children: [
                const SizedBox(width: _timeWidth),
                for (final day in days)
                  Expanded(
                    child: _DayHead(
                      day: day,
                      chosen: day == selected,
                      isToday: day == today,
                      onTap: () => onPick(day),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            SizedBox(
              height: hours * _hourHeight,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: _timeWidth,
                    child: Stack(
                      children: [
                        for (var h = 0; h < hours; h++)
                          Positioned(
                            top: h * _hourHeight - 1,
                            left: 0,
                            right: 4,
                            child: Text(
                              '${(from ~/ 60) + h}:00',
                              textAlign: TextAlign.right,
                              style: AppTheme.label(context)
                                  .copyWith(fontSize: 11),
                            ),
                          ),
                      ],
                    ),
                  ),
                  for (var i = 0; i < 7; i++)
                    Expanded(
                      child: _DayColumn(
                        blocks: blocks[i]!,
                        from: from,
                        hours: hours,
                        hourHeight: _hourHeight,
                        chosen: days[i] == selected,
                        nowMinute: days[i] == today ? nowMinute : null,
                        onTap: () => onPick(days[i]),
                      ),
                    ),
                ],
              ),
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
              ],
            ),
          ],
        ),
      ),
    );
  }
}

enum _Kind { lesson, booking, request, cancelled }

class _Block {
  const _Block(this.start, this.end, this.title, this.kind);

  final int start, end;
  final String title;
  final _Kind kind;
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
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final line = AppTheme.line(context);
    double y(int minute) => (minute - from) / 60 * hourHeight;
    final now = nowMinute;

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
            for (var h = 1; h < hours; h++)
              Positioned(
                top: h * hourHeight,
                left: 0,
                right: 0,
                child: Container(height: 1, color: line),
              ),
            for (final b in blocks)
              Positioned(
                top: y(b.start) + 1,
                left: 1,
                right: 1,
                height: (y(b.end) - y(b.start) - 2).clamp(14, double.infinity),
                child: _BlockView(block: b),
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
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 2),
      decoration: BoxDecoration(
        color: fill,
        border: border,
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        block.title,
        overflow: TextOverflow.fade,
        style: TextStyle(
          color: ink,
          fontSize: 11,
          height: 1.15,
          fontWeight: FontWeight.w600,
          decoration: block.kind == _Kind.cancelled
              ? TextDecoration.lineThrough
              : null,
        ),
      ),
    );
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
