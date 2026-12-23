import 'dart:typed_data';

import '../models/booking.dart';
import '../models/lab_models.dart';
import '../models/lab_records.dart';
import '../models/semester.dart';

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

  /// Applies [change] to the newest stored week of [semesterId], so two
  /// people editing at once do not undo each other.
  Future<void> editTimetable(
    String semesterId,
    Map<int, List<ScheduleEntry>> Function(Map<int, List<ScheduleEntry>> week)
    change,
  );

  /// Creates or updates a semester, its name, days and classes.
  Future<void> saveSemester(Semester semester);
  Future<void> removeSemester(String id);

  /// Days the lab is closed: a public holiday, a break.
  Future<void> saveHoliday(Holiday holiday);
  Future<void> removeHoliday(String id);

  /// Cancels one class on one date ("2026-12-02"), with a reason, or puts it
  /// back when [reason] is null. The board leaves a cancelled class out of
  /// that day only: no early cooling, no "nobody came".
  ///
  /// A lecturer's change carries the class as the semester keeps it, so the
  /// database can check the class is theirs.
  Future<void> setClassCancelled(
    String date,
    String entryId,
    String? reason,
    LabUser by, {
    String? semesterId,
  });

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
  /// and keeps who did it and why. With [notice], the board is asked in the
  /// same step to tell the person.
  Future<void> cancelBooking(
    Booking booking,
    Booking removed,
    LabUser by,
    String reason, {
    PersonNotice? notice,
  });

  Future<void> saveSettings(LabSettings settings);
  Future<void> saveDevices(List<EquipmentItem> devices);
  Future<void> removeDevice(String id);

  Future<void> saveUser(LabUser user);

  /// The signed-in person's own phone number and profile photo.
  Future<void> saveMyPhone(String uid, String phone);

  /// The cancellations a person has been told about, the latest 50.
  Future<void> saveSeenNotices(String uid, List<String> keys);
  Future<void> saveMyPhoto(String uid, Uint8List jpeg);
  Future<void> removeUser(String id);

  Future<void> reportProblem({
    required String location,
    required String note,
    required LabUser by,
    Uint8List? photoPng,
  });

  /// Closes a problem, with what was done and a photo of the fix if given.
  Future<void> markFixed(
    String id,
    LabUser by, {
    String note = '',
    Uint8List? photoPng,
  });

  /// Removes a wrong or old problem record, with its photos.
  Future<void> deleteProblem(String id);

  /// The photo taken when it was reported, or with [after] of the fix.
  Future<Uint8List?> loadProblemPhoto(String id, {bool after = false});
}
