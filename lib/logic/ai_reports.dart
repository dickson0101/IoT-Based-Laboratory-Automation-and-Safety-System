import 'dart:convert';

import '../models/booking.dart';
import '../models/lab_models.dart';
import '../models/lab_records.dart';
import 'lab_time.dart';

/// A2 and A3. Every number and time here is worked out by the program; the
/// language model only puts the facts into words, and a person can always
/// see and change what it wrote.
class AiReports {
  const AiReports._();

  // --- A2: one alarm ----------------------------------------------------------

  /// What is known about [alert], one fact a line, in the lab's time.
  /// [peakSmokeMv] and [peakTempC] are the highest readings recorded while it
  /// lasted, when they could be loaded.
  static String eventFacts(
    AlertItem alert, {
    int? peakSmokeMv,
    double? peakTempC,
  }) {
    String at(DateTime t) {
      final w = LabTime.wall(t);
      return '${LabTime.key(w)} ${LabTime.two(w.hour)}:${LabTime.two(w.minute)}';
    }

    return [
      'Event: ${alert.title}',
      'Began: ${at(alert.occurredAt)}',
      if (alert.smokeMilliVolts case final mv?)
        'Smoke sensor at the start: $mv mV',
      if (alert.temperatureC case final c?)
        'Temperature at the start: ${c.toStringAsFixed(1)} C',
      if (peakSmokeMv != null) 'Highest smoke reading: $peakSmokeMv mV',
      if (peakTempC != null)
        'Highest temperature: ${peakTempC.toStringAsFixed(1)} C',
      if (alert.confirmedAt case final t?) 'Confirmed as an alarm: ${at(t)}',
      if (alert.acknowledgedBy case final name?) 'Handled by: $name',
      if (alert.responseTime case final wait?)
        'Time until someone responded: ${LabTime.duration(wait)}',
      if (alert.clearedAt case final t?) 'Readings back to normal: ${at(t)}',
      if (alert.closedAt case final t?) 'Room checked and closed: ${at(t)}',
      if (alert.checkedBy case final name?) 'Room checked by: $name',
      if (alert.outcome case final o?)
        'Cause given by staff: ${switch (o) {
          CheckOutcome.real => 'a real smoke or heat event',
          CheckOutcome.falseAlarm => 'a false alarm',
          CheckOutcome.test => 'a test',
        }}',
      'What the board did by itself the moment it became an alarm (not '
          'caused by any person): cooling and other devices off, lights kept '
          'as they were, a photo taken.',
    ].join('\n');
  }

  static String eventPrompt(String facts) => '''
You help the technician of a university teaching laboratory write the report for one smoke or heat alarm. Use ONLY the facts below; never invent a cause, a name, a reading or a time. Plain English for non-technical readers.

Answer with JSON only: {"summary":"...","advice":"..."}
- summary: 2 to 4 sentences on what happened, in order, with the times and the response time.
- advice: one practical next step suited to the cause given (for a false alarm or a test, say what to check so it does not happen again; if no cause is given, say the cause should be confirmed).

Facts:
$facts''';

  /// The draft for the report box, or a [FormatException].
  static String eventDraft(String answer) {
    final json = _object(answer);
    final summary = _text(json['summary']);
    final advice = _text(json['advice']);
    if (summary.isEmpty) throw const FormatException('No summary.');
    return advice.isEmpty
        ? summary
        : '$summary\n\nSuggested next step: $advice';
  }

  // --- A3: the day ------------------------------------------------------------

  /// Yesterday and today in numbers. [today] is the lab's wall-clock day.
  /// Demo records are left out. [minutesRecordedYesterday] is how many of
  /// the board's once-a-minute records arrived, when it could be counted.
  static String dayFacts({
    required DateTime today,
    required Map<int, List<ScheduleEntry>> schedule,
    required List<Booking> bookings,
    required List<BookingRecord> bookingRecords,
    required List<AttendanceItem> attendance,
    required List<AlertItem> alerts,
    required List<HealthItem> health,
    int? minutesRecordedYesterday,
  }) {
    final yesterday = today.subtract(const Duration(days: 1));
    final todayKey = LabTime.key(today);
    final yesterdayKey = LabTime.key(yesterday);
    String dayName(DateTime d) => LabTime.weekdays[d.weekday - 1];
    bool onDay(DateTime moment, String key) =>
        LabTime.key(LabTime.wall(moment)) == key;

    List<ScheduleEntry> classesOn(DateTime d) => [...?schedule[d.weekday - 1]];
    String classLine(ScheduleEntry e) =>
        '${e.startTime}-${e.endTime} ${e.subject}'
        '${e.lecturer.isEmpty ? '' : ' (${e.lecturer})'}';

    final yClasses = classesOn(yesterday);
    final yBookings = [
      for (final r in bookingRecords)
        if (r.booking.date == yesterdayKey) r.booking,
    ];
    final yAttendance = [
      for (final a in attendance)
        if (a.date == yesterdayKey && !a.demo) a,
    ];
    final yAlerts = [
      for (final a in alerts)
        if (!a.demo && !a.isLegacy && onDay(a.occurredAt, yesterdayKey)) a,
    ];
    final yHealth = [
      for (final h in health)
        if (onDay(h.createdAt, yesterdayKey)) h,
    ];
    final openHealth = [
      for (final h in health)
        if (h.open) h,
    ];
    final tClasses = classesOn(today);
    final tBookings = [
      for (final b in bookings)
        if (b.date == todayKey) b,
    ]..sort((a, b) => a.startMinute.compareTo(b.startMinute));

    return [
      'Yesterday ($yesterdayKey, ${dayName(yesterday)}):',
      '- Classes: ${yClasses.isEmpty ? 'none' : yClasses.map(classLine).join('; ')}',
      '- Bookings: ${yBookings.length}',
      for (final a in yAttendance)
        '- ${switch (a.result) {
          AttendanceResult.noShow => 'Nobody came to',
          AttendanceResult.notArrived => 'Nobody arrived on time for',
          AttendanceResult.arrived => 'Late arrival for',
        }} ${a.title} at ${LabTime.clock(a.start)}',
      '- Alarms: ${yAlerts.isEmpty ? 'none' : yAlerts.map((a) => '${a.title}${a.outcome == null ? '' : ' (${a.outcome!.label})'}').join('; ')}',
      '- Equipment problems found: ${yHealth.isEmpty ? 'none' : yHealth.map((h) => h.location).join('; ')}',
      if (minutesRecordedYesterday != null)
        '- Minutes the board was online and sending readings: '
            '$minutesRecordedYesterday of 1440',
      'Today ($todayKey, ${dayName(today)}):',
      '- Classes: ${tClasses.isEmpty ? 'none' : tClasses.map(classLine).join('; ')}',
      '- Bookings: ${tBookings.isEmpty ? 'none' : tBookings.map((b) => '${LabTime.clock(b.startMinute)}-${LabTime.clock(b.endMinute)}').join('; ')}',
      '- Equipment problems still open: ${openHealth.isEmpty ? 'none' : openHealth.map((h) => h.location).join('; ')}',
    ].join('\n');
  }

  /// The same day in numbers, for the tiles on Home and the History file.
  static Map<String, int> dayStats({
    required DateTime today,
    required Map<int, List<ScheduleEntry>> schedule,
    required List<Booking> bookings,
    required List<AttendanceItem> attendance,
    required List<AlertItem> alerts,
    required List<HealthItem> health,
    int? minutesRecordedYesterday,
  }) {
    final yesterdayKey = LabTime.key(today.subtract(const Duration(days: 1)));
    final todayKey = LabTime.key(today);
    bool onDay(DateTime moment, String key) =>
        LabTime.key(LabTime.wall(moment)) == key;
    return {
      'classesToday': (schedule[today.weekday - 1] ?? const []).length,
      'bookingsToday': bookings.where((b) => b.date == todayKey).length,
      'alarmsYesterday': alerts
          .where(
            (a) => !a.demo && !a.isLegacy && onDay(a.occurredAt, yesterdayKey),
          )
          .length,
      'noShowsYesterday': attendance
          .where(
            (a) =>
                a.date == yesterdayKey &&
                !a.demo &&
                a.result == AttendanceResult.noShow,
          )
          .length,
      'openProblems': health.where((h) => h.open).length,
      'minutesOnlineYesterday': ?minutesRecordedYesterday,
    };
  }

  static String dayPrompt(String facts) => '''
You write the short daily note at the top of a university teaching laboratory's app, read by lab staff. Use ONLY the facts below; never invent numbers, names or events. Do not talk about money or electricity cost.

Answer with JSON only: {"insight":"..."}
- 2 to 4 short sentences in plain English: what stood out yesterday, what to expect today, and at most one practical suggestion (for example a sensor to check, or a class nobody came to).
- If nothing notable happened, say so in one sentence and give today's plan.

Facts:
$facts''';

  /// The note, or a [FormatException].
  static String dayInsight(String answer) {
    final text = _text(_object(answer)['insight']);
    if (text.isEmpty) throw const FormatException('No insight.');
    return text.length > 1000 ? '${text.substring(0, 999)}…' : text;
  }

  // --- shared -----------------------------------------------------------------

  static Map<Object?, Object?> _object(String answer) {
    final start = answer.indexOf('{');
    final end = answer.lastIndexOf('}');
    if (start < 0 || end <= start) {
      throw const FormatException('The answer had no JSON in it.');
    }
    final json = jsonDecode(answer.substring(start, end + 1));
    if (json is! Map) throw const FormatException('Not a JSON object.');
    return json;
  }

  static String _text(Object? v) => v is String ? v.trim() : '';
}
