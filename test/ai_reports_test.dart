import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lab_monitoring_system/data/daily_insight_store.dart';
import 'package:lab_monitoring_system/logic/ai_reports.dart';
import 'package:lab_monitoring_system/models/booking.dart';
import 'package:lab_monitoring_system/models/lab_models.dart';
import 'package:lab_monitoring_system/models/lab_records.dart';
import 'package:lab_monitoring_system/state/lab_state.dart';
import 'package:lab_monitoring_system/widgets/daily_insight_card.dart';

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
      expect(facts, contains('Highest smoke reading: 2300 mV'));
      expect(facts, contains('Cause given by staff: a test'));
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

  group('A3 daily note', () {
    final today = DateTime.utc(2026, 11, 27); // a Friday
    const entry = ScheduleEntry(
      id: 's1',
      subject: 'Embedded Systems',
      startTime: '9:00 AM',
      endTime: '11:00 AM',
      lecturer: 'Dr. Irene',
      room: 'Lab B03',
    );

    String facts() => AiReports.dayFacts(
      today: today,
      schedule: {
        3: [entry], // Thursday
        4: [entry], // Friday
      },
      bookings: const [
        Booking(
          id: 'b2',
          date: '2026-11-27',
          startMinute: 14 * 60,
          endMinute: 15 * 60,
          purpose: 'Project',
          byId: 'u',
          byName: 'Sam',
        ),
      ],
      bookingRecords: const [
        BookingRecord(
          booking: Booking(
            id: 'b1',
            date: '2026-11-26',
            startMinute: 600,
            endMinute: 660,
            purpose: 'Project',
            byId: 'u',
            byName: 'Sam',
          ),
        ),
      ],
      attendance: const [
        AttendanceItem(
          id: 'a1',
          title: 'Embedded Systems',
          date: '2026-11-26',
          start: 540,
          end: 660,
        ),
        AttendanceItem(
          id: 'a2',
          title: 'Demo class',
          date: '2026-11-26',
          start: 600,
          end: 660,
          demo: true,
        ),
      ],
      alerts: [
        AlertItem(
          id: 'e1',
          title: 'Smoke detected',
          category: AlertCategory.safety,
          stage: AlertStage.checked,
          occurredAt: labAt(2026, 11, 26, 15, 0),
          outcome: CheckOutcome.falseAlarm,
        ),
        AlertItem(
          id: 'e2',
          title: 'Room too hot',
          category: AlertCategory.temperature,
          stage: AlertStage.checked,
          occurredAt: labAt(2026, 11, 26, 16, 0),
          demo: true,
        ),
      ],
      health: [
        HealthItem(
          id: 'h1',
          fromBoard: true,
          location: 'Temperature sensor',
          note: '',
          open: true,
          createdAt: labAt(2026, 11, 26, 10, 0),
        ),
      ],
      minutesRecordedYesterday: 1302,
    );

    test('yesterday and today come from the records, demo left out', () {
      final f = facts();
      expect(f, contains('Yesterday (2026-11-26, Thursday)'));
      expect(f, contains('Today (2026-11-27, Friday)'));
      expect(f, contains('9:00 AM-11:00 AM Embedded Systems (Dr. Irene)'));
      expect(f, contains('Nobody came to Embedded Systems'));
      expect(f, isNot(contains('Demo class')));
      expect(f, contains('Alarms: Smoke detected (False alarm)'));
      expect(f, isNot(contains('Room too hot')));
      expect(f, contains('Equipment problems found: Temperature sensor'));
      expect(f, contains('Equipment problems still open: Temperature sensor'));
      expect(f, contains('online and sending readings: 1302 of 1440'));
      expect(f, contains('- Bookings: 1'));
    });

    test('the prompt keeps money out and the answer is read', () {
      expect(AiReports.dayPrompt('x'), contains('Do not talk about money'));
      expect(
        AiReports.dayInsight('{"insight":"A quiet day. Two classes today."}'),
        'A quiet day. Two classes today.',
      );
      expect(() => AiReports.dayInsight('{}'), throwsFormatException);
    });
  });

  testWidgets('the note pops up with its words, marked as written by AI', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showDailyNote(
              context,
              const DailyInsight('A quiet day yesterday.', {}, '2026-11-28'),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Written by AI'), findsOneWidget);
    expect(find.text('OK'), findsOneWidget);
    expect(find.text('A quiet day yesterday.'), findsOneWidget);
  });

  testWidgets('without Firebase or a note, nothing shows', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: LabScope(
          state: LabState(),
          child: const Scaffold(body: DailyInsightCard()),
        ),
      ),
    );
    expect(find.text("Today's note"), findsNothing);
  });
}
