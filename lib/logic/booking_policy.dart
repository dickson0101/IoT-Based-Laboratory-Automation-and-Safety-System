import '../models/booking.dart';

/// How much of one day a person has booked, for the daily limit (O5), and
/// how far ahead anyone may book.
///
/// The no-show rules (late, released after 30 minutes, three no-shows mean
/// approval) were taken out on 2026-12-01: the board only knows that
/// somebody is in, not who. It still switches the cooling off when nobody
/// comes to a class or booking, to save energy.
class BookingPolicy {
  BookingPolicy({required this.bookings, required this.records});

  static const daysAhead = 14;

  final List<Booking> bookings;
  final List<BookingRecord> records;

  /// The half hours that count towards [userId]'s limit on [date]. What was
  /// cancelled does not.
  Set<int> countedSlots(String date, String userId) => {
    for (final r in records)
      if (r.booking.date == date && r.booking.byId == userId)
        ...r.booking.slots.toSet().difference(r.changedSlots),
    for (final b in bookings)
      if (b.date == date && b.byId == userId) ...b.slots,
  };
}
