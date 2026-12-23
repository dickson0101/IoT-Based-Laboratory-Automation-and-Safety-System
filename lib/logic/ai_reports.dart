import '../models/lab_records.dart';
import 'lab_time.dart';
import 'json_answer.dart';

/// The words of an alarm report. Every number and time here is worked out by the program; the
/// language model only puts the facts into words, and a person can always
/// see and change what it wrote.
class AiReports {
  const AiReports._();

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
        'Gas sensor at the start: $mv mV',
      if (alert.temperatureC case final c?)
        'Temperature at the start: ${c.toStringAsFixed(1)} C',
      if (peakSmokeMv != null) 'Highest gas reading: $peakSmokeMv mV',
      if (peakTempC != null)
        'Highest temperature: ${peakTempC.toStringAsFixed(1)} C',
      if (alert.confirmedAt case final t?) 'Confirmed as an alarm: ${at(t)}',
      if (alert.acknowledgedBy case final name?) 'Handled by: $name',
      if (alert.responseTime case final wait?)
        'Time until someone responded: ${LabTime.duration(wait)}',
      if (alert.clearedAt case final t?) 'Readings back to normal: ${at(t)}',
      if (alert.closedAt case final t?)
        alert.stage == AlertStage.dismissed
            ? 'Closed by itself, the air was normal again: ${at(t)}'
            : 'Room checked and closed: ${at(t)}',
      if (alert.level case final level?) 'Highest level: ${level.label}',
      if (alert.raisedBy case final name?)
        'Raised to High by the technician $name',
      if (alert.checkedBy case final name?) 'Closed by the technician: $name',
      if (alert.checkedHow case final how?)
        'How the room was checked: ${how == 'person' ? 'someone went into the room' : 'on the camera'}',
      if (alert.outcome case final o?)
        'Cause given by the technician: ${switch (o) {
          CheckOutcome.real => 'a real gas or heat event',
          CheckOutcome.falseAlarm => 'no problem found (a false alarm)',
          CheckOutcome.test => 'a test',
        }}',
      'What the board did by itself (not caused by any person): at Medium '
          'it told the technicians in the app and took a photo; at High it '
          'also told everybody by email and WhatsApp, switched the cooling '
          'and other devices off and kept the lights as they were.',
    ].join('\n');
  }

  static String eventPrompt(String facts) => '''
You help the technician of a university teaching laboratory write the report for one gas or heat alarm. Use ONLY the facts below; never invent a cause, a name, a reading or a time. Plain English for non-technical readers.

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

  static Map<Object?, Object?> _object(String answer) {
    final json = jsonInAnswer(answer);
    if (json is! Map) throw const FormatException('Not a JSON object.');
    return json;
  }

  static String _text(Object? v) => v is String ? v.trim() : '';
}
