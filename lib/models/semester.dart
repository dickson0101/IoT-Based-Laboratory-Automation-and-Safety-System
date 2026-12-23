import '../logic/lab_time.dart';
import 'lab_models.dart';

/// One semester and its own weekly timetable. A new semester starts with its
/// own classes, so semester 2 never inherits semester 1's by mistake; the
/// day decides which semester's classes count.
///
/// Stored at labs/{lab}/semesters/{id}. The board reads the one that covers
/// today.
class Semester {
  const Semester({
    required this.id,
    required this.name,
    this.from,
    this.to,
    this.week = const {},
  });

  final String id;

  /// "Semester 1, 2026/27".
  final String name;

  /// The first and last day, "2026-09-01", both included. Saved semesters
  /// always have both; null (only in tests and the old single timetable)
  /// means no limit.
  final String? from;
  final String? to;

  /// 0 is Monday ... 6 is Sunday.
  final Map<int, List<ScheduleEntry>> week;

  static const maxName = 40;

  /// The longest a semester may be.
  static const maxDays = 366;

  bool covers(String dayKey) =>
      (from == null || dayKey.compareTo(from!) >= 0) &&
      (to == null || dayKey.compareTo(to!) <= 0);

  int get classCount => week.values.fold(0, (n, day) => n + day.length);

  DateTime? get firstDay => from == null ? null : _day(from!);
  DateTime? get lastDay => to == null ? null : _day(to!);

  /// "1 Sep to 20 Dec 2026", or "" without dates.
  String get dates {
    final a = firstDay, b = lastDay;
    if (a == null || b == null) return '';
    final first = a.year == b.year
        ? LabTime.date(a)
        : '${LabTime.date(a)} ${a.year}';
    return '$first to ${LabTime.date(b)} ${b.year}';
  }

  /// Week 1 is the week (Monday to Sunday) the semester starts in; null
  /// without a start date.
  int? weekOf(DateTime day) {
    final first = firstDay;
    if (first == null) return null;
    final monday = first.subtract(Duration(days: first.weekday - 1));
    // By calendar date, so a local or a UTC day counts the same.
    final date = DateTime.utc(day.year, day.month, day.day);
    return date.difference(monday).inDays ~/ 7 + 1;
  }

  /// Whether [day]'s weekly classes include [entry] (odd or even weeks).
  bool holds(ScheduleEntry entry, DateTime day) =>
      entry.weeks.holdsIn(weekOf(day) ?? 1);

  /// Whether [other]'s days and this one's share a day.
  bool overlaps(Semester other) {
    final a = from, b = to, c = other.from, d = other.to;
    if (a == null || b == null || c == null || d == null) return false;
    return a.compareTo(d) <= 0 && c.compareTo(b) <= 0;
  }

  Semester copyWith({
    String? name,
    String? from,
    String? to,
    Map<int, List<ScheduleEntry>>? week,
  }) => Semester(
    id: id,
    name: name ?? this.name,
    from: from ?? this.from,
    to: to ?? this.to,
    week: week ?? this.week,
  );

  static DateTime _day(String key) => LabTime.dayOf(key);
}
