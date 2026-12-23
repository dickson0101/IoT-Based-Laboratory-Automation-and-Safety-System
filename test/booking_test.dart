import 'package:flutter_test/flutter_test.dart';
import 'package:lab_monitoring_system/logic/free_times.dart';
import 'package:lab_monitoring_system/models/booking.dart';
import 'package:lab_monitoring_system/models/lab_models.dart';

import 'support/example_lab.dart';

void main() {
  group('freeTimes', () {
    test('the whole day is free when nothing is on', () {
      expect(freeTimes(busy: [], openFrom: 480, openTo: 1080), [
        (start: 480, end: 1080),
      ]);
    });

    test('free times fall between classes', () {
      final free = freeTimes(
        busy: [(start: 600, end: 720), (start: 840, end: 960)],
        openFrom: 480,
        openTo: 1080,
      );
      expect(free, [
        (start: 480, end: 600),
        (start: 720, end: 840),
        (start: 960, end: 1080),
      ]);
    });

    test('overlapping and unsorted busy times are merged', () {
      final free = freeTimes(
        busy: [(start: 700, end: 800), (start: 600, end: 720)],
        openFrom: 480,
        openTo: 1080,
      );
      expect(free, [(start: 480, end: 600), (start: 800, end: 1080)]);
    });

    test('gaps shorter than half an hour are not offered', () {
      final free = freeTimes(
        busy: [(start: 480, end: 600), (start: 620, end: 1080)],
        openFrom: 480,
        openTo: 1080,
      );
      expect(free, isEmpty);
    });

    test('start and end choices step by half an hour', () {
      const range = (start: 725, end: 840);
      expect(startChoices(range), [750, 780, 810]);
      expect(endChoices(range, 780), [810, 840]);
    });
  });

  group('Bookings', () {
    final monday = DateTime.utc(2026, 11, 23);

    test('half hours become one booking again', () {
      BookingPart part(int slot, String id) => BookingPart(
        date: '2026-11-23',
        slot: slot,
        bookingId: id,
        purpose: 'Study',
        byId: 'u',
        byName: 'Someone',
      );
      final grouped = Booking.group([
        part(21, 'a'),
        part(20, 'a'),
        part(22, 'b'),
      ]);
      expect(grouped, hasLength(2));
      expect(grouped.first.startMinute, 600);
      expect(grouped.first.endMinute, 660);
      expect(grouped.first.documentIds, ['2026-11-23_20', '2026-11-23_21']);
    });

    test('free times skip the past, classes and other bookings', () {
      // 9:30: class 9-11, booking 12-1, class 2-4, open until 6.
      expect(exampleLab().freeTimesOn(monday), [
        (start: 11 * 60, end: 12 * 60),
        (start: 13 * 60, end: 14 * 60),
        (start: 16 * 60, end: 18 * 60),
      ]);
    });

    test('a day that has passed has no free times', () {
      expect(exampleLab().freeTimesOn(DateTime.utc(2026, 11, 22)), isEmpty);
    });

    test('another date of the same weekday has its class, not the booking', () {
      final free = exampleLab().freeTimesOn(DateTime.utc(2026, 11, 30));
      expect(free, contains((start: 11 * 60, end: 14 * 60)));
    });

    test('nothing can be booked before the schedule has loaded', () {
      final lab = exampleLab()..clear();
      expect(lab.freeTimesOn(monday), isEmpty);
    });

    test('a student booking is saved at once, with no approval', () async {
      final backend = FakeBackend();
      final lab = exampleLab(role: UserRole.student, backend: backend)
        ..applyBookings(const []);
      final error = await lab.book(
        day: monday,
        start: 11 * 60,
        end: 12 * 60,
        purpose: ' Study ',
      );
      expect(error, isNull);
      final booking = backend.writes.single.$2! as Booking;
      expect(booking.date, '2026-11-23');
      expect(booking.purpose, 'Study');
      expect(booking.byId, 'uid-student');
    });

    test('a clash is refused', () async {
      final backend = FakeBackend();
      final lab = exampleLab(backend: backend);
      for (final (start, end) in [
        (570, 630),
        (690, 750),
        (840, 900),
        (660, 675),
      ]) {
        final error = await lab.book(
          day: monday,
          start: start,
          end: end,
          purpose: 'X',
        );
        expect(error, isNotNull, reason: '$start-$end');
      }
      expect(backend.writes, isEmpty);
    });

    test('a purpose is needed, up to 80 characters', () async {
      final lab = exampleLab();
      Future<String?> book(String purpose) =>
          lab.book(day: monday, start: 660, end: 720, purpose: purpose);
      expect(await book('  '), isNotNull);
      expect(await book('x' * 81), isNotNull);
      expect(await book('x' * 80), isNull);
    });
  });
}
