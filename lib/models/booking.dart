/// A booking of the lab for one date.
///
/// It is stored as one document for each half hour, which is what stops two
/// bookings overlapping; [Booking.group] puts those back together. A booking
/// exists only once approved, and the board treats it as a class.
class Booking {
  const Booking({
    required this.id,
    required this.date,
    required this.startMinute,
    required this.endMinute,
    required this.purpose,
    required this.byId,
    required this.byName,
  });

  final String id;

  /// "2026-11-22", in the lab's time.
  final String date;

  /// Minutes after midnight.
  final int startMinute;
  final int endMinute;

  final String purpose;
  final String byId;
  final String byName;

  static const slotMinutes = 30;

  /// Midnight of [date], in the lab's time.
  DateTime get day => DateTime.parse('${date}T00:00:00Z');

  /// Which of the day's 48 half hours it covers.
  List<int> get slots => [
    for (var m = startMinute; m < endMinute; m += slotMinutes) m ~/ slotMinutes,
  ];

  /// The documents this booking is stored as.
  List<String> get documentIds => [for (final s in slots) '${date}_$s'];

  Booking part({String? id, int? start, int? end}) => Booking(
    id: id ?? this.id,
    date: date,
    startMinute: start ?? startMinute,
    endMinute: end ?? endMinute,
    purpose: purpose,
    byId: byId,
    byName: byName,
  );

  static List<Booking> group(Iterable<BookingPart> parts) {
    final sorted = parts.toList()
      ..sort((a, b) {
        final byDate = a.date.compareTo(b.date);
        return byDate != 0 ? byDate : a.slot.compareTo(b.slot);
      });
    final result = <Booking>[];
    for (final part in sorted) {
      final start = part.slot * slotMinutes;
      final last = result.isEmpty ? null : result.last;
      if (last != null &&
          last.id == part.bookingId &&
          last.date == part.date &&
          last.endMinute == start) {
        result.last = Booking(
          id: last.id,
          date: last.date,
          startMinute: last.startMinute,
          endMinute: start + slotMinutes,
          purpose: last.purpose,
          byId: last.byId,
          byName: last.byName,
        );
      } else {
        result.add(
          Booking(
            id: part.bookingId,
            date: part.date,
            startMinute: start,
            endMinute: start + slotMinutes,
            purpose: part.purpose,
            byId: part.byId,
            byName: part.byName,
          ),
        );
      }
    }
    return result;
  }
}

/// One stored half hour.
class BookingPart {
  const BookingPart({
    required this.date,
    required this.slot,
    required this.bookingId,
    required this.purpose,
    required this.byId,
    required this.byName,
  });

  final String date;
  final int slot;
  final String bookingId;
  final String purpose;
  final String byId;
  final String byName;
}

enum RequestState { waiting, approved, declined }

/// A booking over the daily limit, for an administrator to decide.
///
/// It holds no time while it waits: otherwise one person could block a whole
/// day just by asking. Approving it creates the booking.
class BookingRequest {
  const BookingRequest({
    required this.booking,
    required this.state,
    this.requestedAt,
  });

  final Booking booking;

  /// When it was asked, by the server's clock, so a phone cannot jump the
  /// line. Null only until the server has filled it in.
  final DateTime? requestedAt;
  final RequestState state;

  bool get isWaiting => state == RequestState.waiting;
}

enum ChangeKind {
  cancelled,

  /// Given to a lecturer who needed the lab.
  moved,

  /// The rest after a moved part, now a booking of its own.
  split,
}

/// Something done to a booking after it was made.
class BookingChange {
  const BookingChange({
    required this.kind,
    required this.start,
    required this.end,
    required this.byName,
    this.reason = '',
    this.toName = '',
  });

  final ChangeKind kind;

  /// The minutes it took out of the booking.
  final int start;
  final int end;
  final String byName;
  final String reason;
  final String toName;
}

/// A booking as it was made, kept after its half hours are cancelled or
/// taken, so that nobody's booking just disappears.
class BookingRecord {
  const BookingRecord({
    required this.booking,
    this.changes = const [],
    this.excusedBy,
  });

  final Booking booking;
  final List<BookingChange> changes;
  final String? excusedBy;

  Set<int> get changedSlots => {
    for (final c in changes)
      for (var m = c.start; m < c.end; m += Booking.slotMinutes)
        m ~/ Booking.slotMinutes,
  };
}

/// A message for one person, sent by the lab board by email and WhatsApp:
/// for now, that an administrator cancelled their booking. The app writes
/// it to labs/{lab}/outbox/{id}; the board sends it and records how it went.
class PersonNotice {
  const PersonNotice({
    required this.id,
    required this.email,
    required this.phone,
    required this.subject,
    required this.text,
  });

  /// Short, so it fits the board's 48-character key.
  final String id;

  /// Empty when there is none.
  final String email;

  /// Digits with the country code, or empty.
  final String phone;
  final String subject;

  /// At most [maxText] characters, what the board can hold.
  final String text;

  static const maxText = 300;
}
