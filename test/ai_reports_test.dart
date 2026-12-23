import 'package:flutter_test/flutter_test.dart';
import 'package:lab_monitoring_system/logic/ai_reports.dart';
import 'package:lab_monitoring_system/models/lab_records.dart';

/// A moment given as the lab's wall clock (UTC+8).
DateTime labAt(int y, int m, int d, int h, int min) =>
    DateTime.utc(y, m, d, h, min).subtract(const Duration(hours: 8));

void main() {
  group('A2 event report', () {
    final began = labAt(2026, 11, 27, 14, 5);
    final alert = AlertItem(
      id: 'e1',
      title: 'Smoke detected',
      category: AlertCategory.safety,
      stage: AlertStage.checked,
      occurredAt: began,
      confirmedAt: began.add(const Duration(seconds: 30)),
      acknowledged: true,
      acknowledgedBy: 'Tom Tech',
      acknowledgedAt: began.add(const Duration(minutes: 2, seconds: 30)),
      clearedAt: began.add(const Duration(minutes: 9)),
      closedAt: began.add(const Duration(minutes: 12)),
      checkedBy: 'Tom Tech',
      outcome: CheckOutcome.test,
      smokeMilliVolts: 1450,
    );

    test('the facts carry the program\'s times, in lab time', () {
      final facts = AiReports.eventFacts(alert, peakSmokeMv: 2300);
      expect(facts, contains('Began: 2026-11-27 14:05'));
      expect(facts, contains('Confirmed as an alarm: 2026-11-27 14:05'));
      expect(facts, contains('Handled by: Tom Tech'));
      expect(facts, contains('Time until someone responded: 2 min'));
      expect(facts, contains('Highest gas reading: 2300 mV'));
      expect(facts, contains('Cause given by the technician: a test'));
      expect(facts, isNot(contains('Highest temperature')));
    });

    test('the prompt forbids inventing anything', () {
      final prompt = AiReports.eventPrompt('Event: Smoke');
      expect(prompt, contains('never invent'));
      expect(prompt, contains('Event: Smoke'));
    });

    test('the answer becomes the draft, advice on its own line', () {
      expect(
        AiReports.eventDraft(
          '{"summary":"Smoke at 14:05 during a test.","advice":"Warn the '
          'technician before tests."}',
        ),
        'Smoke at 14:05 during a test.\n\nSuggested next step: Warn the '
        'technician before tests.',
      );
      expect(
        AiReports.eventDraft('{"summary":"Only this.","advice":""}'),
        'Only this.',
      );
      expect(
        () => AiReports.eventDraft('{"advice":"x"}'),
        throwsFormatException,
      );
    });
  });
}
