// O5: up to the daily limit a booking is approved at once; over it, an
// administrator approves.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lab_monitoring_system/main.dart';
import 'package:lab_monitoring_system/models/booking.dart';
import 'package:lab_monitoring_system/models/lab_models.dart';
import 'package:lab_monitoring_system/models/lab_records.dart';
import 'package:lab_monitoring_system/state/lab_state.dart';

import 'fake_auth.dart';
import 'support/example_lab.dart';

final monday = DateTime.utc(2026, 11, 23);

BookingRequest request({
  String id = 'request-1',
  int start = 16 * 60,
  int end = 18 * 60,
  RequestState state = RequestState.waiting,
  UserRole by = UserRole.student,
  String date = '2026-11-23',
  int askedMinutesAgo = 10,
}) => BookingRequest(
  requestedAt: exampleNow.subtract(Duration(minutes: askedMinutesAgo)),
  booking: Booking(
    id: id,
    date: date,
    startMinute: start,
    endMinute: end,
    purpose: 'Long FYP test',
    byId: person(by).id,
    byName: person(by).name,
  ),
  state: state,
);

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

void main() {
  late FakeBackend backend;
  setUp(() => backend = FakeBackend());

  group('The limit', () {
    test('is 2 hours until an administrator changes it', () {
      expect(const LabSettings().bookingLimitMinutes, 120);
    });

    test('up to the limit is approved at once', () async {
      // The student already has 12 to 1.
      final lab = exampleLab(role: UserRole.student, backend: backend);
      final error = await lab.book(
        day: monday,
        start: 660,
        end: 720,
        purpose: 'Study',
      );
      expect(error, isNull);
      expect(backend.writes.single.$1, 'book');
      expect(backend.lastLimit, 120);
    });

    test('half an hour over waits for an administrator', () async {
      final lab = exampleLab(role: UserRole.student, backend: backend);
      expect(lab.needsApproval(monday, 780, 840), isFalse);
      expect(lab.needsApproval(monday, 960, 1050), isTrue);
      final error = await lab.book(
        day: monday,
        start: 960,
        end: 1050,
        purpose: 'Study',
      );
      expect(error, isNull);
      expect(backend.writes.single.$1, 'request');
    });

    test('it counts the day that is booked, not the day of booking', () {
      final lab = exampleLab(role: UserRole.student);
      final tuesday = DateTime.utc(2026, 11, 24);
      expect(lab.needsApproval(tuesday, 480, 600), isFalse);
      expect(lab.needsApproval(tuesday, 480, 630), isTrue);
    });

    test("somebody else's bookings do not count against me", () {
      final lab = exampleLab(role: UserRole.viewer);
      expect(lab.needsApproval(monday, 960, 1080), isFalse);
    });

    test('technicians and lecturers have the same limit', () {
      for (final role in [UserRole.technician, UserRole.viewer]) {
        final lab = exampleLab(role: role);
        expect(lab.needsApproval(monday, 600, 750), isTrue, reason: role.name);
      }
    });

    test('an administrator does not ask themselves', () async {
      final lab = exampleLab(backend: backend);
      expect(lab.needsApproval(monday, 780, 840 + 600), isFalse);
      final error = await lab.book(
        day: DateTime.utc(2026, 11, 24),
        start: 480,
        end: 1080,
        purpose: 'Open day',
      );
      expect(error, isNull);
      expect(backend.writes.single.$1, 'book');
      expect(backend.lastLimit, isNull);
    });

    test('follows what the administrator set', () {
      final lab = exampleLab(role: UserRole.student);
      lab.applySettings(lab.settings.copyWith(bookingLimitMinutes: 240));
      expect(lab.needsApproval(monday, 900, 1080), isFalse);
      lab.applySettings(lab.settings.copyWith(bookingLimitMinutes: 60));
      expect(lab.needsApproval(monday, 660, 690), isTrue);
    });

    test('zero means no limit', () {
      final lab = exampleLab(role: UserRole.student);
      lab.applySettings(lab.settings.copyWith(bookingLimitMinutes: 0));
      expect(lab.needsApproval(monday, 480, 1080), isFalse);
    });
  });

  group('Requests', () {
    test('waiting does not hold the time', () {
      final lab = exampleLab(role: UserRole.student);
      final before = lab.freeTimesOn(monday);
      lab.applyBookingRequests([request()]);
      expect(lab.freeTimesOn(monday), before);
      // So the board never prepares the room for it either.
      expect(lab.sessionsOn(monday).map((s) => s.title), [
        'Embedded Systems',
        'FYP testing',
        'Computer Networks Laboratory',
      ]);
    });

    test('the same time cannot be asked for twice', () async {
      final lab = exampleLab(role: UserRole.student, backend: backend)
        ..applyBookingRequests([request()]);
      final error = await lab.book(
        day: monday,
        start: 960,
        end: 1080,
        purpose: 'Again',
      );
      expect(error, isNotNull);
      expect(backend.writes, isEmpty);
    });

    test('only administrators decide', () async {
      for (final role in UserRole.values) {
        final fake = FakeBackend();
        final lab = exampleLab(role: role, backend: fake);
        expect(await lab.approveBooking(request()) == null, role.isAdmin);
        expect(await lab.declineBooking(request()) == null, role.isAdmin);
        expect(fake.writes, hasLength(role.isAdmin ? 2 : 0));
      }
    });

    test('a time that was taken cannot be approved', () async {
      final lab = exampleLab(backend: backend);
      final taken = request(start: 720, end: 780);
      expect(lab.canApprove(taken), isFalse);
      expect(await lab.approveBooking(taken), isNotNull);
      expect(await lab.declineBooking(taken), isNull);
      expect(backend.writes.single.$1, 'decline');
    });

    test('a decided request is not decided again', () async {
      final lab = exampleLab(backend: backend);
      for (final state in [RequestState.approved, RequestState.declined]) {
        expect(await lab.approveBooking(request(state: state)), isNotNull);
        expect(await lab.declineBooking(request(state: state)), isNotNull);
      }
      expect(backend.writes, isEmpty);
    });

    test('the waiting list has no past or decided ones', () {
      final lab = exampleLab()
        ..applyBookingRequests([
          request(),
          request(id: 'earlier', start: 480, end: 540),
          request(id: 'yesterday', date: '2026-11-22'),
          request(id: 'done', state: RequestState.declined),
        ]);
      expect(lab.waitingRequests.map((r) => r.booking.id), ['request-1']);
    });

    test('signing out forgets them', () {
      final lab = exampleLab()..applyBookingRequests([request()]);
      lab.clear();
      expect(lab.bookingRequests, isEmpty);
    });
  });

  group('Who goes first', () {
    test('thirty students, one time: in the order they asked', () {
      // The newest arrives first and the ids sort the other way round, so
      // only the time asked can give the right order.
      final lab = exampleLab()
        ..applyBookingRequests([
          for (var i = 0; i < 30; i++)
            request(id: 'r${99 - i}', askedMinutesAgo: i + 1),
        ]);
      expect(
        [for (final r in lab.waitingRequests) r.booking.id],
        [for (var i = 29; i >= 0; i--) 'r${99 - i}'],
      );
      expect(lab.linePosition(lab.waitingRequests.first), 1);
      expect(lab.linePosition(lab.waitingRequests.last), 30);
      expect(lab.waitingBehind(lab.waitingRequests.first), 29);
    });

    test('asked time counts, not the time of the booking', () {
      final lab = exampleLab()
        ..applyBookingRequests([
          request(id: 'morning', start: 660, end: 720, askedMinutesAgo: 1),
          request(id: 'evening', askedMinutesAgo: 50),
        ]);
      expect(lab.waitingRequests.map((r) => r.booking.id), [
        'evening',
        'morning',
      ]);
    });

    test('only the first in line can be approved', () async {
      final first = request(id: 'first', askedMinutesAgo: 30);
      final second = request(id: 'second', askedMinutesAgo: 20);
      final lab = exampleLab(backend: backend)
        ..applyBookingRequests([second, first]);
      expect(await lab.approveBooking(second), isNotNull);
      expect(backend.writes, isEmpty);
      expect(await lab.approveBooking(first), isNull);
      expect(backend.writes.single.$1, 'approve');
    });

    test('declining the first moves the next one up', () async {
      final second = request(id: 'second', askedMinutesAgo: 20);
      final lab = exampleLab(backend: backend)
        ..applyBookingRequests([
          second,
          request(
            id: 'first',
            askedMinutesAgo: 30,
            state: RequestState.declined,
          ),
        ]);
      expect(lab.linePosition(second), 1);
      expect(await lab.approveBooking(second), isNull);
    });

    test('overlapping by half an hour is the same line', () {
      final later = request(id: 'later', start: 990, end: 1050);
      final lab = exampleLab()
        ..applyBookingRequests([
          request(id: 'sooner', start: 960, end: 1020, askedMinutesAgo: 40),
          later,
        ]);
      expect(lab.linePosition(later), 2);
    });

    test('other times and days have lines of their own', () async {
      final otherTime = request(id: 'other', start: 780, end: 840);
      final otherDay = request(id: 'day', date: '2026-11-24');
      final touching = request(id: 'touching', start: 660, end: 720);
      final lab = exampleLab(backend: backend)
        ..applyBookingRequests([
          request(id: 'first', askedMinutesAgo: 90),
          otherTime,
          otherDay,
          touching,
        ]);
      for (final r in [otherTime, otherDay, touching]) {
        expect(lab.linePosition(r), 1);
      }
      expect(await lab.approveBooking(otherDay), isNull);
    });

    test('once booked, the rest of that line leaves the list', () {
      final lab = exampleLab();
      final requests = [
        for (var i = 0; i < 30; i++) request(id: 'r$i', askedMinutesAgo: i + 1),
      ];
      lab.applyBookingRequests(requests);
      final before = lab.bookings;
      lab.applyBookings([...before, requests.last.booking]);
      expect(lab.waitingRequests, isEmpty);

      // Cancelled: they come back in the same order.
      lab.applyBookings(before);
      expect(lab.waitingRequests.first.booking.id, 'r29');
    });

    test('a request without a server time yet goes last', () {
      final lab = exampleLab()
        ..applyBookingRequests([
          BookingRequest(
            booking: request(id: 'a-new').booking,
            state: RequestState.waiting,
          ),
          request(id: 'z-old'),
        ]);
      expect(lab.waitingRequests.first.booking.id, 'z-old');
    });

    testWidgets('the administrator sees the order and one Approve', (
      tester,
    ) async {
      final lab = exampleLab(backend: backend)
        ..applyBookingRequests([
          request(id: 'third', askedMinutesAgo: 5),
          request(id: 'first', askedMinutesAgo: 30),
          request(id: 'second', askedMinutesAgo: 20),
        ]);
      await open(tester, lab);
      await tapText(tester, '3 bookings to approve');
      expect(find.textContaining('First in line'), findsOneWidget);
      expect(find.textContaining('2 waiting behind'), findsOneWidget);
      expect(find.textContaining('Number 2 in line'), findsOneWidget);
      expect(find.textContaining('Number 3 in line'), findsOneWidget);
      expect(find.textContaining('Asked 9:00 am'), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Approve'), findsOneWidget);
      await tapText(tester, 'Approve');
      expect((backend.writes.single.$2! as BookingRequest).booking.id, 'first');
    });

    testWidgets('a long line is one row on the Schedule', (tester) async {
      final lab = exampleLab()
        ..applyBookingRequests([
          for (var i = 0; i < 30; i++)
            request(id: 'r$i', askedMinutesAgo: i + 1),
        ]);
      await open(tester, lab);
      await tapText(tester, 'Schedule');
      expect(find.widgetWithText(TextButton, 'Review'), findsOneWidget);
      expect(find.textContaining('29 waiting behind'), findsOneWidget);
    });

    testWidgets('students are told the rule', (tester) async {
      final lab = exampleLab(role: UserRole.student)
        ..applyBookingRequests([request()]);
      await open(tester, lab);
      await tapText(tester, 'Schedule');
      expect(find.textContaining('asked first goes first'), findsOneWidget);
    });
  });

  group('In the app', () {
    testWidgets('over the limit asks instead of booking', (tester) async {
      final lab = exampleLab(role: UserRole.student, backend: backend)
        ..applySettings(const LabSettings(bookingLimitMinutes: 60));
      await open(tester, lab);
      await tapText(tester, 'Schedule');
      await tester.tap(find.widgetWithText(TextButton, 'Book').first);
      await settle(tester);
      expect(find.textContaining('administrator must approve'), findsOneWidget);
      await tester.enterText(find.byType(TextField).last, 'Study');
      await tapText(tester, 'Ask for approval');
      expect(backend.writes.single.$1, 'request');
      expect(find.textContaining('Booked.'), findsNothing);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('an administrator sees it on Home and approves', (
      tester,
    ) async {
      final lab = exampleLab(backend: backend)
        ..applyBookingRequests([request()]);
      await open(tester, lab);
      // A request is not a safety matter.
      expect(lab.look, HomeLook.normal);
      await tapText(tester, '1 booking to approve');
      expect(find.text('Long FYP test'), findsOneWidget);
      await tapText(tester, 'Approve');
      expect(backend.writes.single.$1, 'approve');
    });

    testWidgets('it is also under Settings, to decline', (tester) async {
      final lab = exampleLab(backend: backend)
        ..applyBookingRequests([request()]);
      await open(tester, lab);
      await tapText(tester, 'Settings');
      await tapText(tester, 'Booking requests');
      await tapText(tester, 'Decline');
      expect(backend.writes, isEmpty); // asks first
      await tapText(tester, 'Decline');
      expect(backend.writes.single.$1, 'decline');
    });

    testWidgets('the person sees waiting and not approved', (tester) async {
      final lab = exampleLab(role: UserRole.student)
        ..applyBookingRequests([
          request(),
          request(
            id: 'request-2',
            start: 780,
            end: 840,
            state: RequestState.declined,
          ),
        ]);
      await open(tester, lab);
      expect(find.text('1 booking to approve'), findsNothing);
      await tapText(tester, 'Schedule');
      expect(find.textContaining('Waiting for approval'), findsOneWidget);
      expect(find.textContaining('Not approved'), findsOneWidget);
    });

    testWidgets('the administrator sets the limit', (tester) async {
      await open(tester, exampleLab(backend: backend));
      await tapText(tester, 'Settings');
      await tapText(tester, 'Name, room and booking rules');
      await tapText(tester, '2 h');
      await tapText(tester, '4 h');
      await tapText(tester, 'Save changes');
      final saved = backend.writes.single.$2! as LabSettings;
      expect(saved.bookingLimitMinutes, 240);
    });
  });
}
