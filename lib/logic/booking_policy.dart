import '../models/booking.dart';
import '../models/lab_records.dart';
import 'lab_time.dart';

/// How a booking turned out.
enum BookingOutcome {
  normal,

  /// Nobody by 15 minutes, and it is not over: they may still come.
  notArrived,

  /// Nobody by 15 minutes, then someone came. Never counted against them.
  late,

  /// Nobody came at all, or not before the time was taken.
  noShow,
}

/// What happens when a booking is not kept (spec v2.1, O6).
///
/// The board only reports whether somebody came: it cannot tell who. This
/// works out the rest from those reports and what was booked.
class BookingPolicy {
  BookingPolicy({
    required this.bookings,
    required this.records,
    required List<AttendanceItem> attendance,
  }) {
    for (final item in attendance) {
      if (item.demo) continue;
      final key = _key(item.date, item.sessionId);
      switch (item.result) {
        case AttendanceResult.notArrived:
          _absent[key] = item;
        case AttendanceResult.arrived:
          _arrived.add(key);
        case AttendanceResult.noShow:
          break; // a class
      }
    }
  }

  /// Bookings are in half hours, so letting go any sooner would free nothing.
  static const releaseAfterMinutes = 30;
  static const daysAhead = 14;
  static const noShowLimit = 3;
  static const noShowWindow = Duration(days: 30);
  static const approvalPeriod = Duration(days: 14);

  final List<Booking> bookings;
  final List<BookingRecord> records;

  final Map<String, AttendanceItem> _absent = {};
  final Set<String> _arrived = {};

  static String _key(String date, String id) => '$date/$id';

  bool cameLate(Booking b) {
    final key = _key(b.date, b.id);
    return _absent.containsKey(key) && _arrived.contains(key);
  }

  /// When others may book what is left of [b], or null if they may not.
  DateTime? releasedAt(Booking b) {
    final key = _key(b.date, b.id);
    final absent = _absent[key];
    if (absent == null || _arrived.contains(key)) return null;
    // Counted from the start the board saw: [b] may be only what is left.
    return LabTime.moment(b.date, absent.start + releaseAfterMinutes);
  }

  bool isReleased(Booking b, DateTime now) {
    final at = releasedAt(b);
    return at != null &&
        !now.isBefore(at) &&
        now.isBefore(LabTime.moment(b.date, b.endMinute));
  }

  BookingOutcome outcome(BookingRecord record, DateTime now) {
    final b = record.booking;
    final key = _key(b.date, b.id);
    if (!_absent.containsKey(key)) return BookingOutcome.normal;
    // Cancelled, or given to a lecturer, before it could be a no-show.
    final excusedByChange = record.changes.any(
      (c) =>
          c.kind != ChangeKind.split &&
          c.start <= b.startMinute + releaseAfterMinutes,
    );
    if (excusedByChange) return BookingOutcome.normal;
    if (_arrived.contains(key)) return BookingOutcome.late;
    if (!now.isBefore(LabTime.moment(b.date, b.endMinute))) {
      return BookingOutcome.noShow;
    }
    final changed = record.changedSlots;
    final taken = bookings.any(
      (other) =>
          other.date == b.date &&
          other.byId != b.byId &&
          other.slots.any(
            (slot) => b.slots.contains(slot) && !changed.contains(slot),
          ),
    );
    return taken ? BookingOutcome.noShow : BookingOutcome.notArrived;
  }

  /// Until when [userId] needs approval for every booking, or null.
  DateTime? approvalNeededUntil(String userId, DateTime now) {
    final missed = [
      for (final r in records)
        if (r.booking.byId == userId &&
            r.excusedBy == null &&
            outcome(r, now) == BookingOutcome.noShow)
          LabTime.moment(r.booking.date, r.booking.startMinute),
    ]..sort();
    DateTime? until;
    for (var last = noShowLimit - 1; last < missed.length; last++) {
      final first = last - noShowLimit + 1;
      if (missed[last].difference(missed[first]) <= noShowWindow) {
        until = missed[last].add(approvalPeriod);
      }
    }
    return until != null && until.isAfter(now) ? until : null;
  }

  /// The half hours that count towards [userId]'s limit on [date]. A missed
  /// booking still counts; what was cancelled or given away does not.
  Set<int> countedSlots(String date, String userId) => {
    for (final r in records)
      if (r.booking.date == date && r.booking.byId == userId)
        ...r.booking.slots.toSet().difference(r.changedSlots),
    for (final b in bookings)
      if (b.date == date && b.byId == userId) ...b.slots,
  };
}
