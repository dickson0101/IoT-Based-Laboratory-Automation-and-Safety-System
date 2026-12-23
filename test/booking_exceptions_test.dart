// Bookings: cancelling, walk-ins and hoarding.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lab_monitoring_system/main.dart';
import 'package:lab_monitoring_system/models/booking.dart';
import 'package:lab_monitoring_system/models/lab_models.dart';
import 'package:lab_monitoring_system/models/lab_status.dart';
import 'package:lab_monitoring_system/state/lab_state.dart';
import 'package:lab_monitoring_system/widgets/cancelled_notice.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_auth.dart';
import 'support/example_lab.dart';

const today = '2026-11-23';
final monday = DateTime.utc(2026, 11, 23);

/// A moment in the lab on Monday 23 November.
DateTime at(int hour, [int minute = 0]) =>
    DateTime.utc(2026, 11, 23, hour - 8, minute);

Booking make({
  String id = 'b1',
  String date = today,
  int start = 11 * 60,
  int end = 13 * 60,
  UserRole by = UserRole.student,
}) => Booking(
  id: id,
  date: date,
  startMinute: start,
  endMinute: end,
  purpose: 'FYP testing',
  byId: person(by).id,
  byName: person(by).name,
);

LabStatus board(DateTime now, {bool occupied = false}) => LabStatus(
  updatedAt: now,
  safety: const SafetyStatus(level: SafetyLevel.normal),
  temperatureC: 28,
  occupied: occupied,
);

/// The 11-to-1 booking at [now].
LabState scene({
  UserRole role = UserRole.viewer,
  DateTime? now,
  bool occupied = false,
  FakeBackend? backend,
  Booking? booking,
  List<BookingChange> changes = const [],
}) {
  final time = now ?? at(11, 35);
  final b = booking ?? make();
  return exampleLab(
      role: role,
      backend: backend,
      clock: () => time,
      status: board(time, occupied: occupied),
    )
    ..applyBookings([b])
    ..applyBookingRecords([BookingRecord(booking: b, changes: changes)]);
}

bool offers(LabState lab, int start) =>
    lab.freeTimesOn(monday).any((f) => f.start <= start && start < f.end);

Future<void> settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pump(const Duration(milliseconds: 500));
}

Future<void> open(WidgetTester tester, LabState lab) async {
  tester.view.physicalSize = const Size(412, 2600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    LaboratoryApp(auth: FakeAuth(savedSession: true), state: lab),
  );
  await tester.pump(const Duration(milliseconds: 2000));
  await settle(tester);
}

Future<void> tapText(WidgetTester tester, String text) async {
  await tester.ensureVisible(find.text(text).last);
  await tester.pump();
  await tester.tap(find.text(text).last);
  await settle(tester);
}

Future<void> openSchedule(WidgetTester tester, LabState lab) async {
  await open(tester, lab);
  await tapText(tester, 'Schedule');
}

void main() {
  late FakeBackend backend;
  setUp(() => backend = FakeBackend());

  group('Cancelling', () {
    test('your own, before it starts, without a reason', () async {
      final lab = scene(
        role: UserRole.student,
        now: at(10, 59),
        backend: backend,
      );
      expect(await lab.cancelBooking(lab.bookings.first), isNull);
      expect(backend.lastRemoved!.slots, [22, 23, 24, 25]);
    });

    test('not once it has started', () async {
      final lab = scene(role: UserRole.student, now: at(11), backend: backend);
      expect(await lab.cancelBooking(lab.bookings.first), isNotNull);
      expect(backend.writes, isEmpty);
    });

    test("not somebody else's", () async {
      for (final role in [UserRole.viewer]) {
        final lab = scene(role: role, now: at(9));
        expect(await lab.cancelBooking(lab.bookings.first), isNotNull);
      }
    });

    test('an administrator says why', () async {
      final lab = scene(role: UserRole.administrator, backend: backend);
      expect(await lab.cancelBooking(lab.bookings.first), isNotNull);
      expect(
        await lab.cancelBooking(lab.bookings.first, reason: 'Repairs'),
        isNull,
      );
      expect(backend.lastReason, 'Repairs');
    });

    test('in progress, what was used stays', () async {
      final lab = scene(
        role: UserRole.administrator,
        now: at(12, 10),
        backend: backend,
      );
      await lab.cancelBooking(lab.bookings.first, reason: 'Repairs');
      expect(backend.lastRemoved!.startMinute, 720);
      expect(backend.lastRemoved!.endMinute, 780);
    });

    test('cancelled hours come back', () {
      final b = make();
      final lab = scene(role: UserRole.student, now: at(10))
        ..applyBookings(const [])
        ..applyBookingRecords([
          BookingRecord(
            booking: b,
            changes: const [
              BookingChange(
                kind: ChangeKind.cancelled,
                start: 660,
                end: 780,
                byName: 'Example Student',
              ),
            ],
          ),
        ]);
      expect(lab.bookedMinutes(monday, b.byId), 0);
    });
  });

  group('Booking ids', () {
    test('ids never repeat within the same instant', () async {
      final lab = scene(
        role: UserRole.administrator,
        now: at(9, 30),
        backend: backend,
      );
      await lab.book(day: monday, start: 960, end: 990, purpose: 'A');
      await lab.book(day: monday, start: 990, end: 1020, purpose: 'B');
      final ids = {for (final (_, b) in backend.writes) (b! as Booking).id};
      expect(ids, hasLength(2));
      for (final id in ids) {
        // What the rules and the board's 31-byte field accept.
        expect(id, matches(RegExp(r'^[A-Za-z0-9-]{1,28}$')));
      }
    });
  });

  group('Hoarding and clashes', () {
    test('one person can book 14 days ahead, no further', () {
      final lab = exampleLab(role: UserRole.student);
      var open = 0;
      for (var i = 1; i <= 120; i++) {
        if (lab.freeTimesOn(monday.add(Duration(days: i))).isNotEmpty) open++;
      }
      expect(open, 14);
    });

    test('an administrator can arrange further ahead', () {
      final day = monday.add(const Duration(days: 60));
      expect(exampleLab().freeTimesOn(day), isNotEmpty);
    });

    test('a class over a booking is noticed', () {
      final lab = exampleLab(role: UserRole.administrator);
      ScheduleEntry entry(String start, String end) => ScheduleEntry(
        id: 'new',
        subject: 'New class',
        startTime: start,
        endTime: end,
        lecturer: '',
        room: '',
      );
      List<Booking> under(int day, String start, String end) =>
          lab.bookingsUnder({
            day: [entry(start, end)],
          });
      expect(under(0, '12:30 PM', '1:30 PM'), hasLength(1));
      expect(under(0, '1:00 PM', '2:00 PM'), isEmpty); // only touches it
      expect(under(1, '12:00 PM', '1:00 PM'), isEmpty); // another weekday
    });
  });

  group('Walking in', () {
    test('in use with nothing booked', () {
      final lab = scene(now: at(13, 10), occupied: true);
      expect(lab.inUseUnbooked, isTrue);
    });

    test('not during a booking or class, or while empty', () {
      expect(scene(occupied: true).inUseUnbooked, isFalse);
      expect(exampleLab().inUseUnbooked, isFalse);
      expect(scene(now: at(13, 10)).inUseUnbooked, isFalse);
    });

    testWidgets('the Schedule says somebody is in', (tester) async {
      await openSchedule(tester, scene(now: at(13, 10), occupied: true));
      expect(find.text('In use now, not booked'), findsOneWidget);
    });
  });

  group('On the Schedule', () {
    testWidgets('a student cancels their own', (tester) async {
      final lab = exampleLab(role: UserRole.student, backend: backend);
      await openSchedule(tester, lab);
      await tester.ensureVisible(find.byTooltip('Cancel booking'));
      await tester.tap(find.byTooltip('Cancel booking'));
      await settle(tester);
      expect(backend.writes, isEmpty);
      await tapText(tester, 'Cancel it');
      expect(backend.writes.single.$1, 'cancel');
    });

    testWidgets('an administrator cancels with a reason', (tester) async {
      await openSchedule(tester, exampleLab(backend: backend));
      await tester.ensureVisible(find.byTooltip('Cancel booking'));
      await tester.tap(find.byTooltip('Cancel booking'));
      await settle(tester);
      await tapText(tester, 'Cancel it');
      expect(backend.writes, isEmpty);
      await tester.enterText(find.byType(TextField).last, 'Repairs');
      await tapText(tester, 'Cancel it');
      expect(backend.lastReason, 'Repairs');
      // The board is asked in the same step to tell the student.
      final notice = backend.lastNotice!;
      expect(notice.email, 'student@example.test');
      expect(notice.text, contains('Repairs'));
      expect(notice.text, contains('Example Administrator'));
      expect(notice.text.length, lessThanOrEqualTo(PersonNotice.maxText));
      expect(notice.id, matches(RegExp(r'^c-[A-Za-z0-9-]{1,40}$')));
    });

    testWidgets('cancelling your own sends nobody a message', (tester) async {
      final lab = exampleLab(role: UserRole.student, backend: backend);
      expect(await lab.cancelBooking(lab.bookings.first), isNull);
      expect(backend.lastNotice, isNull);
    });

    testWidgets('the student is told once, with the reason', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final lab = exampleLab(role: UserRole.student)
        ..applyBookings(const [])
        ..applyBookingRecords([
          BookingRecord(
            booking: make(),
            changes: const [
              BookingChange(
                kind: ChangeKind.cancelled,
                start: 660,
                end: 780,
                byName: 'Example Administrator',
                reason: 'Aircon repair',
              ),
            ],
          ),
        ]);
      await tester.pumpWidget(
        LabScope(
          state: lab,
          child: const MaterialApp(home: Scaffold(body: CancelledNotice())),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Your booking was cancelled'), findsOneWidget);
      expect(find.text('Reason: Aircon repair'), findsOneWidget);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      // Not again, on this phone.
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        LabScope(
          state: lab,
          child: const MaterialApp(home: Scaffold(body: CancelledNotice())),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Your booking was cancelled'), findsNothing);
    });

    testWidgets('a cancellation of your own is not announced', (tester) async {
      final lab = exampleLab(role: UserRole.student)
        ..applyBookingRecords([
          BookingRecord(
            booking: make(),
            changes: const [
              BookingChange(
                kind: ChangeKind.cancelled,
                start: 660,
                end: 780,
                byName: 'Example Student',
              ),
            ],
          ),
        ]);
      expect(lab.cancelledForMe('uid-student'), isEmpty);
    });

    testWidgets('the student sees who changed it and why', (tester) async {
      final lab = exampleLab(role: UserRole.student)
        ..applyBookings(const [])
        ..applyBookingRecords([
          BookingRecord(
            booking: make(),
            changes: const [
              BookingChange(
                kind: ChangeKind.moved,
                start: 660,
                end: 780,
                byName: 'Example Administrator',
                toName: 'Example Lecturer',
                reason: 'Urgent replacement class',
              ),
            ],
          ),
        ]);
      await openSchedule(tester, lab);
      expect(find.textContaining('Given to Example Lecturer'), findsOneWidget);
      expect(find.textContaining('Urgent replacement class'), findsOneWidget);
    });

    testWidgets('a class over a booking asks first', (tester) async {
      await openSchedule(
        tester,
        exampleLab(role: UserRole.administrator, backend: backend)
          ..applyBookings([make(start: 540, end: 660)]),
      );
      await tester.tap(find.byTooltip('Add class'));
      await settle(tester);
      await tester.enterText(
        find.widgetWithText(TextField, 'Subject'),
        'Robotics',
      );
      await tapText(tester, 'Add class');
      expect(find.text('1 booking at the same time'), findsOneWidget);
      expect(backend.writes, isEmpty);
      await tapText(tester, 'Keep them');
      expect(backend.writes.single.$1, 'timetable');
    });

    testWidgets('or cancels those bookings, telling the person why', (
      tester,
    ) async {
      await openSchedule(
        tester,
        exampleLab(role: UserRole.administrator, backend: backend)
          ..applyBookings([make(start: 540, end: 660)]),
      );
      await tester.tap(find.byTooltip('Add class'));
      await settle(tester);
      await tester.enterText(
        find.widgetWithText(TextField, 'Subject'),
        'Robotics',
      );
      await tapText(tester, 'Add class');
      await tapText(tester, 'Cancel them');
      expect(backend.writes.map((w) => w.$1), ['cancel', 'timetable']);
      expect(backend.lastReason, 'A class is now at this time.');
    });
  });
}
