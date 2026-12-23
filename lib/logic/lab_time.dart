/// Days and times as the lab and the board count them: UTC+8, whatever the
/// phone's own time zone is set to.
class LabTime {
  const LabTime._();

  static const _offset = Duration(hours: 8);

  static const weekdays = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];
  static const weekdayShort = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  static const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  /// The lab's wall clock at [moment].
  static DateTime wall(DateTime moment) => moment.toUtc().add(_offset);

  /// Midnight of [wallTime]'s day, for stepping from day to day.
  static DateTime day(DateTime wallTime) =>
      DateTime.utc(wallTime.year, wallTime.month, wallTime.day);

  /// The moment it is [minute] on [date] in the lab.
  static DateTime moment(String date, int minute) =>
      dayOf(date).add(Duration(minutes: minute)).subtract(_offset);

  static int minuteOf(DateTime wallTime) =>
      wallTime.hour * 60 + wallTime.minute;

  /// "2026-11-22".
  static String key(DateTime wallTime) =>
      '${wallTime.year}-${two(wallTime.month)}-${two(wallTime.day)}';

  /// Midnight of the day a [key] names, as [day] gives it.
  static DateTime dayOf(String key) => DateTime.parse('${key}T00:00:00Z');

  static String two(int n) => n.toString().padLeft(2, '0');

  /// "15:42": the 24-hour clock everywhere, so a time on one screen reads
  /// the same as on the timetable (the user's review, 2026-12-21).
  static String clock(int minute) => hm(minute);

  /// The lab's clock at [moment]: "15:42".
  static String clockAt(DateTime moment) => clock(minuteOf(wall(moment)));

  /// "9:00", "15:42": the 24-hour clock, as the timetable's hour lines are.
  static String hm(int minute) => '${(minute ~/ 60) % 24}:${two(minute % 60)}';

  /// "9:00–11:00".
  static String span(int start, int end) => '${hm(start)}–${hm(end)}';

  /// "2 h", "1 h 30 min", "30 min".
  static String hours(int minutes) {
    if (minutes < 60) return '$minutes min';
    final rest = minutes % 60;
    return rest == 0 ? '${minutes ~/ 60} h' : '${minutes ~/ 60} h $rest min';
  }

  static String date(DateTime wallTime) =>
      '${wallTime.day} ${months[wallTime.month - 1]}';

  /// "15:42" today; "20 Nov, 15:42" on any other day, so old data can
  /// never pass for new.
  static String stamp(DateTime moment, DateTime now) {
    final at = wall(moment);
    final today = wall(now);
    final time = clock(minuteOf(at));
    if (key(at) == key(today)) return time;
    final year = at.year == today.year ? '' : ' ${at.year}';
    return '${date(at)}$year, $time';
  }

  static String duration(Duration value) {
    final minutes = value.inMinutes;
    if (minutes < 1) return '${value.inSeconds} s';
    if (minutes < 60) return '$minutes min';
    return '${minutes ~/ 60} h ${minutes % 60} min';
  }
}
