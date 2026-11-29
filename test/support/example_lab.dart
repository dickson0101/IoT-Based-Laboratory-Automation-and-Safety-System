// Example data for the tests and the layout preview only. The app in lib/
// has none: it shows what the cloud holds, or says that it does not know.

import 'dart:typed_data';

import 'package:lab_monitoring_system/data/lab_backend.dart';
import 'package:lab_monitoring_system/models/booking.dart';
import 'package:lab_monitoring_system/models/lab_models.dart';
import 'package:lab_monitoring_system/models/lab_records.dart';
import 'package:lab_monitoring_system/models/lab_status.dart';
import 'package:lab_monitoring_system/state/lab_state.dart';

/// Monday 23 November 2026, 9:30 am in the lab.
final exampleNow = DateTime.utc(2026, 11, 23, 1, 30);

/// Records what would be written, and can be told to fail.
class FakeBackend implements LabBackend {
  final List<(String, Object?)> writes = [];
  SaveFailure? failure;
  int? lastLimit;
  List<Booking> lastReplacing = const [];
  Booking? lastRemoved;
  Booking? lastTail;
  String? lastReason;
  Map<int, List<ScheduleEntry>> storedWeek = {};

  Future<void> _write(String what, [Object? value]) async {
    if (failure case final error?) throw error;
    writes.add((what, value));
  }

  @override
  Future<void> sendCommand(String key, Map<String, Object?> fields) =>
      _write('command:$key', fields);

  @override
  Future<void> acknowledgeAlert(String id, LabUser by) =>
      _write('acknowledge', id);

  @override
  Future<void> saveReport(String id, String text) => _write('report', text);

  @override
  Future<void> editTimetable(
    Map<int, List<ScheduleEntry>> Function(Map<int, List<ScheduleEntry>> week)
    change,
  ) async {
    await _write('timetable');
    storedWeek = change(storedWeek);
  }

  @override
  Future<void> setClassCancelled(
    String date,
    String entryId,
    String? reason,
    LabUser by,
  ) => _write(reason == null ? 'restoreClass' : 'cancelClass', (
    date,
    entryId,
    reason,
  ));

  @override
  Future<void> createBooking(
    Booking booking, {
    required int? limitMinutes,
    List<Booking> replacing = const [],
  }) {
    lastLimit = limitMinutes;
    lastReplacing = replacing;
    return _write('book', booking);
  }

  @override
  Future<void> requestBooking(Booking booking) => _write('request', booking);

  @override
  Future<void> approveBooking(
    BookingRequest request,
    LabUser by, {
    List<Booking> replacing = const [],
  }) {
    lastReplacing = replacing;
    return _write('approve', request);
  }

  @override
  Future<void> declineBooking(BookingRequest request, LabUser by) =>
      _write('decline', request);

  @override
  Future<void> cancelBooking(
    Booking booking,
    Booking removed,
    LabUser by,
    String reason,
  ) {
    lastRemoved = removed;
    lastReason = reason;
    return _write('cancel', booking);
  }

  @override
  Future<void> giveBooking({
    required Booking original,
    required Booking gift,
    required Booking? tail,
    required LabUser by,
    required String reason,
  }) {
    lastTail = tail;
    lastReason = reason;
    return _write('give', gift);
  }

  @override
  Future<void> excuseBooking(BookingRecord record, LabUser by) =>
      _write('excuse', record);

  @override
  Future<void> saveSettings(LabSettings settings) =>
      _write('settings', settings);

  @override
  Future<void> saveDevices(List<EquipmentItem> devices) =>
      _write('devices', devices);

  @override
  Future<void> removeDevice(String id) => _write('removeDevice', id);

  @override
  Future<void> saveUser(LabUser user) => _write('user', user);

  @override
  Future<void> removeUser(String id) => _write('removeUser', id);

  @override
  Future<void> reportProblem({
    required String location,
    required String note,
    required LabUser by,
    Uint8List? photoPng,
  }) => _write('problem', note);

  @override
  Future<void> markFixed(String id, LabUser by) => _write('fixed', id);

  @override
  Future<Uint8List?> loadProblemPhoto(String id) async => null;
}

LabUser person(UserRole role) => LabUser(
  id: 'uid-${role.name}',
  name: 'Example ${role.label}',
  email: '${role.name}@example.test',
  role: role,
);

LabStatus exampleStatus({
  DateTime? at,
  SafetyLevel level = SafetyLevel.normal,
  bool warmingUp = false,
  bool fault = false,
  bool canCheck = false,
  String eventId = '',
  bool manual = false,
  bool oldProgram = false,
  double? temperature = 28.4,
  Map<String, CommandResult> lastCommands = const {},
  DemoStatus demo = const DemoStatus(active: false),
}) {
  final alarm = level == SafetyLevel.confirmed || level == SafetyLevel.clear;
  return LabStatus(
    updatedAt: at ?? exampleNow.subtract(const Duration(seconds: 5)),
    safety: oldProgram
        ? null
        : SafetyStatus(
            level: level,
            warmingUp: warmingUp,
            fault: fault,
            canCheck: canCheck,
            smoke: level != SafetyLevel.normal,
            eventId: eventId,
          ),
    temperatureC: temperature,
    humidityPercent: 78,
    lightLux: 342,
    smokeMilliVolts: level == SafetyLevel.confirmed ? 2410 : 560,
    occupied: true,
    radarPresent: true,
    pirMotion: false,
    lastCommands: lastCommands,
    demo: demo,
    slots: oldProgram
        ? const {}
        : {
            for (var slot = 1; slot <= 3; slot++)
              slot: SlotStatus(
                on: true,
                manual: manual && slot == 2,
                reason: alarm
                    ? SlotReason.safety
                    : manual && slot == 2
                    ? SlotReason.manual
                    : SlotReason.timetable,
                kind: 'light',
              ),
            4: SlotStatus(
              on: !alarm,
              manual: false,
              reason: alarm ? SlotReason.safety : SlotReason.timetable,
              kind: 'cooling',
            ),
            5: const SlotStatus(
              on: false,
              manual: false,
              reason: SlotReason.unused,
              kind: 'none',
            ),
          },
  );
}

AlertItem exampleAlert({
  String id = 'evt-2',
  AlertStage stage = AlertStage.confirmed,
  bool acknowledged = false,
  DateTime? at,
}) {
  final began = at ?? exampleNow.subtract(const Duration(minutes: 2));
  return AlertItem(
    id: id,
    title: 'Smoke detected',
    category: AlertCategory.safety,
    stage: stage,
    occurredAt: began,
    confirmedAt: began,
    smokeMilliVolts: 2300,
    temperatureC: 28.4,
    acknowledged: acknowledged,
    acknowledgedBy: acknowledged ? 'Example Technician' : null,
    acknowledgedAt: acknowledged
        ? began.add(const Duration(seconds: 90))
        : null,
  );
}

/// A lab in the middle of a class, signed in as [role].
LabState exampleLab({
  UserRole role = UserRole.administrator,
  FakeBackend? backend,
  DateTime Function()? clock,
  LabStatus? status,
}) {
  final lab = LabState(
    backend: backend ?? FakeBackend(),
    clock: clock ?? () => exampleNow,
  );
  lab.applyAccount(AccountState.ready, person(role));
  lab.applySettings(
    const LabSettings(
      name: 'Engineering Lab B-03',
      building: 'Block B, Level 3',
      roomNumber: 'B-03',
    ),
  );
  lab.applyStatus(status ?? exampleStatus());
  lab.applySchedule(const {
    0: [
      ScheduleEntry(
        id: 'class-1',
        subject: 'Embedded Systems',
        startTime: '9:00 AM',
        endTime: '11:00 AM',
        lecturer: 'Example Lecturer',
        room: 'B-03',
        group: 'ES-3A',
      ),
      ScheduleEntry(
        id: 'class-2',
        subject: 'Computer Networks Laboratory',
        startTime: '2:00 PM',
        endTime: '4:00 PM',
        lecturer: 'Example Lecturer',
        room: 'B-03',
      ),
    ],
  });
  lab.applyBookings(const [
    Booking(
      id: 'booking-1',
      date: '2026-11-23',
      startMinute: 12 * 60,
      endMinute: 13 * 60,
      purpose: 'FYP testing',
      byId: 'uid-student',
      byName: 'Example Student',
    ),
  ]);
  lab.applyUsers([for (final r in UserRole.values) person(r)]);
  return lab;
}
