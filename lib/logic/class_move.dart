import '../models/lab_models.dart';
import 'timetable_csv.dart';

/// Where a weekly class could move to: every half-hour start, on each day,
/// where the whole class fits inside opening hours without touching another
/// class. Bookings are checked afterwards, as for any class change.
///
/// Returns weekday (0 is Monday) -> start minutes, in order. The class's own
/// place is left out.
Map<int, List<int>> freeStartsFor(
  ScheduleEntry entry,
  int fromDay,
  Map<int, List<ScheduleEntry>> week, {
  required int openFrom,
  required int openTo,
}) {
  final start = TimetableCsv.minutesOf(entry.startTime) ?? 0;
  final end = TimetableCsv.minutesOf(entry.endTime) ?? start;
  final length = end - start;
  if (length <= 0) return const {};

  final found = <int, List<int>>{};
  for (var day = 0; day < 7; day++) {
    final taken = [
      for (final e in week[day] ?? const <ScheduleEntry>[])
        if (e.id != entry.id)
          (
            TimetableCsv.minutesOf(e.startTime) ?? 0,
            TimetableCsv.minutesOf(e.endTime) ?? 0,
          ),
    ];
    final starts = <int>[
      for (var s = (openFrom + 29) ~/ 30 * 30; s + length <= openTo; s += 30)
        if (!(day == fromDay && s == start) &&
            taken.every((t) => s + length <= t.$1 || s >= t.$2))
          s,
    ];
    if (starts.isNotEmpty) found[day] = starts;
  }
  return found;
}
