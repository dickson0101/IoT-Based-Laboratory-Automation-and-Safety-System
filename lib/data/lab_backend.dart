import 'dart:typed_data';

import '../models/booking.dart';
import '../models/lab_models.dart';
import '../models/lab_records.dart';

/// A change that could not be saved, with a message fit to show the user.
class SaveFailure implements Exception {
  const SaveFailure(this.message);
  final String message;
}

/// Everything the app writes. Each one is the result of somebody's tap.
///
/// The real app uses Firestore (`LabCloud`); the tests use a stand-in, so
/// they can check exactly what would be written without a network.
abstract class LabBackend {
  /// Merges one request into `control/commands`. The backend adds the sender
  /// and the server's time.
  Future<void> sendCommand(String key, Map<String, Object?> fields);

  Future<void> acknowledgeAlert(String id, LabUser by);
  Future<void> saveReport(String id, String text);

  /// Applies [change] to the newest stored week, so two people editing at
  /// once do not undo each other.
  Future<void> editTimetable(
    Map<int, List<ScheduleEntry>> Function(Map<int, List<ScheduleEntry>> week)
    change,
  );

  /// Cancels one class on one date ("2026-12-02"), with a reason, or puts it
  /// back when [reason] is null. The board leaves a cancelled class out of
  /// that day only: no early cooling, no "nobody came".
  Future<void> setClassCancelled(
    String date,
    String entryId,
    String? reason,
    LabUser by,
  );

  /// Fails if any of its half hours is already taken, or if it would take
  /// the person over [limitMinutes] for that day (null: no limit for them).
  ///
  /// [replacing] are released bookings whose time it may write over.
  Future<void> createBooking(
    Booking booking, {
    required int? limitMinutes,
    List<Booking> replacing = const [],
  });
  Future<void> requestBooking(Booking booking);

  /// Creates the booking and closes the request, or neither.
  Future<void> approveBooking(
    BookingRequest request,
    LabUser by, {
    List<Booking> replacing = const [],
  });
  Future<void> declineBooking(BookingRequest request, LabUser by);

  /// Removes [removed], all or the rest of [booking], gives those hours back
  /// and keeps who did it and why.
  Future<void> cancelBooking(
    Booking booking,
    Booking removed,
    LabUser by,
    String reason,
  );

  /// Hands [gift], part or all of [original], to a lecturer in one step, so
  /// nobody can book it in between. [tail] is what is left after the part.
  Future<void> giveBooking({
    required Booking original,
    required Booking gift,
    required Booking? tail,
    required LabUser by,
    required String reason,
  });
  Future<void> excuseBooking(BookingRecord record, LabUser by);

  Future<void> saveSettings(LabSettings settings);
  Future<void> saveDevices(List<EquipmentItem> devices);
  Future<void> removeDevice(String id);

  Future<void> saveUser(LabUser user);
  Future<void> removeUser(String id);

  Future<void> reportProblem({
    required String location,
    required String note,
    required LabUser by,
    Uint8List? photoPng,
  });
  Future<void> markFixed(String id, LabUser by);
  Future<Uint8List?> loadProblemPhoto(String id);
}
