// O6: late, no-show, walk-ins, urgent handovers and hoarding.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lab_monitoring_system/logic/booking_policy.dart';
import 'package:lab_monitoring_system/main.dart';
import 'package:lab_monitoring_system/models/booking.dart';
import 'package:lab_monitoring_system/models/lab_models.dart';
import 'package:lab_monitoring_system/models/lab_records.dart';
import 'package:lab_monitoring_system/models/lab_status.dart';
import 'package:lab_monitoring_system/screens/history_screen.dart';
import 'package:lab_monitoring_system/state/lab_state.dart';
import 'package:lab_monitoring_system/theme/app_theme.dart';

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

AttendanceItem report(
  Booking b,
  AttendanceResult result, {
  bool demo = false,
}) => AttendanceItem(
  id: '${b.date}_${b.id}_${result.name}',
  sessionId: b.id,
  title: b.purpose,
  date: b.date,
  start: b.startMinute,
  end: b.endMinute,
  result: result,
  demo: demo,
);

LabStatus board(DateTime now, {bool occupied = false}) => LabStatus(
  updatedAt: now,
  safety: const SafetyStatus(level: SafetyLevel.normal),
  temperatureC: 28,
  occupied: occupied,
);

/// The 11-to-1 booking at [now], with what the board reported about it.
LabState scene({
  UserRole role = UserRole.viewer,
  DateTime? now,
  bool absent = true,
  bool arrived = false,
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
    ..applyBookingRecords([BookingRecord(booking: b, changes: changes)])
    ..applyAttendance([
      if (absent) report(b, AttendanceResult.notArrived),
      if (arrived) report(b, AttendanceResult.arrived),
    ]);
}

/// [daysAgo] whole bookings nobody came to.
LabState missed(
  List<int> daysAgo, {
  UserRole role = UserRole.student,
  Set<int> excused = const {},
  bool demo = false,
  bool arrived = false,
  FakeBackend? backend,
}) {
  final records = <BookingRecord>[];
  final reports = <AttendanceItem>[];
  for (final (index, days) in daysAgo.indexed) {
    final day = monday.subtract(Duration(days: days));
    final b = make(
      id: 'm$index',
      date: day.toIso8601String().substring(0, 10),
      by: role,
    );
    records.add(
      BookingRecord(
        booking: b,
        excusedBy: excused.contains(index) ? 'Example Administrator' : null,
      ),
    );
    reports.add(report(b, AttendanceResult.notArrived, demo: demo));
    if (arrived) reports.add(report(b, AttendanceResult.arrived));
  }
  return exampleLab(role: role, backend: backend)
    ..applyBookingRecords(records)
    ..applyAttendance(reports);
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
    SmartLabApp(auth: FakeAuth(savedSession: true), state: lab),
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

  group('Late or absent', () {
    BookingOutcome outcome(LabState lab) =>
        lab.outcomeOf(lab.bookingRecords.first);

    test('no report is a normal booking', () {
      expect(outcome(scene(absent: false)), BookingOutcome.normal);
    });

    test('nobody by 15 minutes is not yet a no-show', () {
      expect(outcome(scene(now: at(11, 20))), BookingOutcome.notArrived);
      expect(outcome(scene(now: at(12, 59))), BookingOutcome.notArrived);
    });

    test('nobody by the end is a no-show', () {
      expect(outcome(scene(now: at(13))), BookingOutcome.noShow);
    });

    test('arriving late is late, at any time, also afterwards', () {
      expect(outcome(scene(arrived: true)), BookingOutcome.late);
      expect(outcome(scene(arrived: true, now: at(17))), BookingOutcome.late);
    });

    test('an arrival with nothing before it means nothing', () {
      // The board reports one after a restart in the middle of a booking.
      final lab = scene(absent: false, arrived: true, now: at(17));
      expect(outcome(lab), BookingOutcome.normal);
      expect(lab.policy.cameLate(lab.bookings.first), isFalse);
    });

    test('taken before they came is a no-show', () {
      final lab = scene();
      final record = lab.bookingRecords.first;
      lab.applyBookings([
        record.booking.part(end: 690),
        make(id: 'b2', start: 690, by: UserRole.technician),
      ]);
      expect(lab.outcomeOf(record), BookingOutcome.noShow);
    });

    test('cancelled or given away in time is never a no-show', () {
      for (final kind in [ChangeKind.cancelled, ChangeKind.moved]) {
        final lab = scene(
          now: at(17),
          changes: [
            BookingChange(kind: kind, start: 690, end: 780, byName: 'Admin'),
          ],
        );
        expect(outcome(lab), BookingOutcome.normal, reason: kind.name);
      }
    });

    test('giving away only the last part does not excuse the first', () {
      final lab = scene(
        now: at(17),
        changes: const [
          BookingChange(
            kind: ChangeKind.moved,
            start: 750,
            end: 780,
            byName: 'Admin',
          ),
        ],
      );
      expect(outcome(lab), BookingOutcome.noShow);
    });

    test('demo mode does not count', () {
      final b = make();
      final lab = scene(now: at(17))
        ..applyAttendance([report(b, AttendanceResult.notArrived, demo: true)]);
      expect(outcome(lab), BookingOutcome.normal);
    });
  });

  group('Letting the time go', () {
    test('held for 30 minutes', () {
      expect(offers(scene(now: at(11, 16)), 690), isFalse);
      expect(offers(scene(now: at(11, 29)), 690), isFalse);
      expect(offers(scene(now: at(11, 30)), 690), isTrue);
      expect(offers(scene(now: at(12, 10)), 720), isTrue);
    });

    test('the half hour running can be taken, not one that is over', () {
      final lab = scene(now: at(11, 48));
      expect(offers(lab, 690), isTrue);
      expect(offers(lab, 660), isFalse);
    });

    test('they came, so it stays theirs', () {
      expect(offers(scene(arrived: true), 720), isFalse);
    });

    test('someone in right now, so it waits', () {
      expect(offers(scene(occupied: true), 720), isFalse);
    });

    test('the board is offline, so it waits', () {
      final lab = scene()..applyStatus(board(at(11, 20)), fromCache: true);
      expect(lab.online, isFalse);
      expect(offers(lab, 720), isFalse);
    });

    test('without a report from the board it stays held', () {
      expect(offers(scene(absent: false), 720), isFalse);
    });

    test('the absent person does not book their own time again', () {
      expect(offers(scene(role: UserRole.student), 720), isFalse);
    });

    test('booking over it replaces exactly that booking', () async {
      final lab = scene(backend: backend);
      final error = await lab.book(
        day: monday,
        start: 690,
        end: 780,
        purpose: 'Revision',
      );
      expect(error, isNull);
      expect(backend.lastReplacing.map((b) => b.id), ['b1']);
    });

    test('an ordinary booking replaces nothing', () async {
      final lab = scene(backend: backend, absent: false);
      await lab.book(day: monday, start: 960, end: 1020, purpose: 'Study');
      expect(backend.lastReplacing, isEmpty);
    });

    test('a missed booking still counts towards that day', () {
      final lab = scene(role: UserRole.student)
        ..applyBookings([make(id: 'b2', start: 660, by: UserRole.technician)]);
      expect(lab.bookedMinutes(monday, person(UserRole.student).id), 120);
      expect(lab.needsApproval(monday, 960, 990), isTrue);
    });
  });

  group('Three no-shows', () {
    String id(UserRole role) => person(role).id;

    test('two are not punished', () {
      final lab = missed([2, 3]);
      expect(lab.approvalNeededUntil(id(UserRole.student)), isNull);
    });

    test('three in 30 days need approval for 14 days after', () {
      final lab = missed([2, 5, 20]);
      final until = lab.approvalNeededUntil(id(UserRole.student))!;
      // 14 days from 11 am on Saturday the 21st.
      expect(until.isAtSameMomentAs(DateTime.utc(2026, 12, 5, 3)), isTrue);
      expect(lab.needsApproval(monday, 960, 990), isTrue);
    });

    test('every booking then waits, even with no daily limit', () async {
      final lab = missed([2, 5, 20], backend: backend);
      lab.applySettings(lab.settings.copyWith(bookingLimitMinutes: 0));
      await lab.book(day: monday, start: 960, end: 990, purpose: 'Study');
      expect(backend.writes.single.$1, 'request');
    });

    test('three spread over more than 30 days are not', () {
      final lab = missed([2, 20, 33]);
      expect(lab.approvalNeededUntil(id(UserRole.student)), isNull);
    });

    test('it ends by itself', () {
      final lab = missed([15, 16, 17]);
      expect(lab.approvalNeededUntil(id(UserRole.student)), isNull);
    });

    test('excused, demo and late ones do not count', () {
      final student = id(UserRole.student);
      for (final lab in [
        missed([2, 3, 4], excused: {1}),
        missed([2, 3, 4], demo: true),
        missed([2, 3, 4], arrived: true),
      ]) {
        expect(lab.approvalNeededUntil(student), isNull);
      }
    });

    test('one person\'s do not punish another', () {
      final lab = missed([2, 3, 4]);
      expect(lab.approvalNeededUntil(id(UserRole.viewer)), isNull);
    });

    test('only an administrator excuses', () async {
      for (final role in UserRole.values) {
        final lab = missed([2], role: role, backend: FakeBackend());
        final ok = await lab.excuseBooking(lab.bookingRecords.first) == null;
        expect(ok, role.isAdmin, reason: role.name);
      }
    });
  });

  group('Cancelling', () {
    test('your own, before it starts, without a reason', () async {
      final lab = scene(
        role: UserRole.student,
        now: at(10, 59),
        absent: false,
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
      for (final role in [UserRole.viewer, UserRole.technician]) {
        final lab = scene(role: role, now: at(9), absent: false);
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
      final lab = scene(role: UserRole.student, now: at(10), absent: false)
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

  group('A lecturer needs it urgently', () {
    final lecturer = person(UserRole.viewer);

    Future<String?> give(LabState lab, int start, int end) => lab.giveBooking(
      lab.bookings.first,
      to: lecturer,
      start: start,
      end: end,
      reason: 'Urgent replacement class',
    );

    test('all of it, in the lecturer\'s name', () async {
      final lab = scene(
        role: UserRole.administrator,
        now: at(9, 30),
        absent: false,
        backend: backend,
      );
      expect(await give(lab, 660, 780), isNull);
      final gift = backend.writes.single.$2! as Booking;
      expect(gift.byId, lecturer.id);
      expect(gift.purpose, 'Urgent replacement class');
      expect(backend.lastTail, isNull);
    });

    test('part of it leaves a new booking for the rest', () async {
      final lab = scene(
        role: UserRole.administrator,
        now: at(9, 30),
        absent: false,
        backend: backend,
      );
      expect(await give(lab, 690, 750), isNull);
      final tail = backend.lastTail!;
      expect(tail.startMinute, 750);
      expect(tail.endMinute, 780);
      expect(tail.byId, person(UserRole.student).id);
      expect(tail.id, isNot('b1'));
      expect(tail.id, isNot((backend.writes.single.$2! as Booking).id));
    });

    test('more than the 2 hours is fine', () async {
      final lab = scene(
        role: UserRole.administrator,
        now: at(9, 30),
        absent: false,
        booking: make(end: 16 * 60),
        backend: backend,
      );
      expect(await give(lab, 660, 960), isNull);
    });

    test('in progress only the rest, from the half hour running', () async {
      final lab = scene(
        role: UserRole.administrator,
        now: at(11, 40),
        backend: backend,
      );
      expect(lab.giveStarts(lab.bookings.first), [690, 720, 750]);
      expect(await give(lab, 660, 780), isNotNull);
      expect(await give(lab, 690, 780), isNull);
    });

    test('only an administrator', () async {
      for (final role in [UserRole.technician, UserRole.viewer]) {
        final lab = scene(role: role, now: at(9, 30), absent: false);
        expect(await give(lab, 660, 780), isNotNull);
      }
    });

    test('only to a lecturer, and with a reason', () async {
      final lab = scene(role: UserRole.administrator, now: at(9, 30));
      final b = lab.bookings.first;
      expect(
        await lab.giveBooking(
          b,
          to: person(UserRole.student),
          start: 660,
          end: 780,
          reason: 'x',
        ),
        isNotNull,
      );
      expect(
        await lab.giveBooking(
          b,
          to: lecturer,
          start: 660,
          end: 780,
          reason: ' ',
        ),
        isNotNull,
      );
    });

    test('ids never repeat within the same instant', () async {
      final lab = scene(
        role: UserRole.viewer,
        now: at(9, 30),
        absent: false,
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
      final lab = exampleLab(role: UserRole.technician);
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
      final lab = scene(now: at(13, 10), occupied: true, absent: false);
      expect(lab.inUseUnbooked, isTrue);
    });

    test('not during a booking or class, or while empty', () {
      expect(scene(occupied: true).inUseUnbooked, isFalse);
      expect(exampleLab().inUseUnbooked, isFalse);
      expect(scene(now: at(13, 10)).inUseUnbooked, isFalse);
    });

    testWidgets('the Schedule says somebody is in', (tester) async {
      await openSchedule(
        tester,
        scene(now: at(13, 10), occupied: true, absent: false),
      );
      expect(find.text('In use now, not booked'), findsOneWidget);
    });
  });

  group('On the Schedule', () {
    testWidgets('an absent booking says the rest can be booked', (
      tester,
    ) async {
      await openSchedule(tester, scene());
      expect(find.textContaining('rest can be booked'), findsOneWidget);
    });

    testWidgets('before 30 minutes it says held', (tester) async {
      await openSchedule(tester, scene(now: at(11, 20)));
      expect(find.textContaining('Held until 11:30 am'), findsOneWidget);
    });

    testWidgets('the absent person is told it is still theirs', (tester) async {
      await openSchedule(tester, scene(role: UserRole.student));
      expect(find.textContaining('stays yours until'), findsOneWidget);
    });

    testWidgets('late says late', (tester) async {
      await openSchedule(tester, scene(arrived: true, occupied: true));
      expect(find.textContaining('Arrived late'), findsOneWidget);
    });

    testWidgets('a student cancels their own', (tester) async {
      final lab = exampleLab(role: UserRole.student, backend: backend);
      await openSchedule(tester, lab);
      expect(find.byTooltip('Give to a lecturer'), findsNothing);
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
    });

    testWidgets('an administrator gives it to a lecturer', (tester) async {
      await openSchedule(tester, exampleLab(backend: backend));
      await tester.ensureVisible(find.byTooltip('Give to a lecturer'));
      await tester.tap(find.byTooltip('Give to a lecturer'));
      await settle(tester);
      await tapText(tester, 'Choose a lecturer');
      await tapText(tester, person(UserRole.viewer).name);
      await tester.enterText(find.byType(TextField).last, 'Urgent class');
      await tapText(tester, 'Give it');
      final gift = backend.writes.single.$2! as Booking;
      expect(gift.byId, person(UserRole.viewer).id);
      expect(gift.startMinute, 720);
      expect(gift.endMinute, 780);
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

    testWidgets('three no-shows are explained', (tester) async {
      await openSchedule(tester, missed([2, 5, 20]));
      expect(find.textContaining('3 no-shows'), findsOneWidget);
    });

    testWidgets('a class over a booking asks first', (tester) async {
      await openSchedule(
        tester,
        exampleLab(role: UserRole.technician, backend: backend)
          ..applyBookings([make(start: 540, end: 660)]),
      );
      await tester.tap(find.byTooltip('Add class'));
      await settle(tester);
      await tester.enterText(
        find.widgetWithText(TextField, 'Subject'),
        'Robotics',
      );
      await tapText(tester, 'Add class');
      expect(find.text('Booked already'), findsOneWidget);
      expect(backend.writes, isEmpty);
      await tapText(tester, 'Save anyway');
      expect(backend.writes.single.$1, 'timetable');
    });
  });

  testWidgets('History names who, and excuses', (tester) async {
    tester.view.physicalSize = const Size(412, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final lab = missed([2], backend: backend);
    lab.applyAccount(AccountState.ready, person(UserRole.administrator));
    await tester.pumpWidget(
      LabScope(
        state: lab,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const HistoryScreen(),
        ),
      ),
    );
    await settle(tester);
    expect(find.textContaining('Example Student'), findsOneWidget);
    expect(find.text('Did not come'), findsOneWidget);
    await tapText(tester, 'Excuse');
    expect(backend.writes.single.$1, 'excuse');
  });
}
