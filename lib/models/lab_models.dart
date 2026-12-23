import 'package:flutter/material.dart';

/// Severity levels shared by alerts and sensor readings.
enum StatusLevel { normal, warning, critical, offline }

extension StatusLevelDisplay on StatusLevel {
  String get label => switch (this) {
    StatusLevel.normal => 'Normal',
    StatusLevel.warning => 'Warning',
    StatusLevel.critical => 'Critical',
    StatusLevel.offline => 'Offline',
  };

  /// Semantic status colours, tuned to stay above 4.5:1 on the surface layer.
  Color color(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return switch (this) {
      StatusLevel.normal =>
        dark ? const Color(0xFF4ADE80) : const Color(0xFF15803D),
      StatusLevel.warning =>
        dark ? const Color(0xFFFBBF24) : const Color(0xFF9A6700),
      StatusLevel.critical =>
        dark ? const Color(0xFFFB7185) : const Color(0xFFB42318),
      StatusLevel.offline =>
        dark ? const Color(0xFF98A1B0) : const Color(0xFF5B6472),
    };
  }

  /// Low-alpha wash used behind status chips.
  Color surface(BuildContext context) => color(context).withValues(alpha: 0.12);
}

/// Which weeks of the semester a class is held in. Week 1 is the week the
/// semester starts in.
enum WeekPattern {
  every('all', 'Every week'),
  odd('odd', 'Odd weeks (1, 3, 5...)'),
  even('even', 'Even weeks (2, 4, 6...)');

  const WeekPattern(this.code, this.label);

  /// What is stored, and what the CSV and the board read.
  final String code;
  final String label;

  /// From "odd", "even", "all", or the words a timetable might print
  /// ("Odd week", "ganjil", "genap", "单周", "双周"); every week otherwise.
  static WeekPattern parse(String? text) {
    final t = (text ?? '').trim().toLowerCase();
    if (t.contains('odd') || t.contains('ganjil') || t.contains('单')) {
      return WeekPattern.odd;
    }
    if (t.contains('even') || t.contains('genap') || t.contains('双')) {
      return WeekPattern.even;
    }
    return WeekPattern.every;
  }

  bool holdsIn(int week) => switch (this) {
    WeekPattern.every => true,
    WeekPattern.odd => week.isOdd,
    WeekPattern.even => week.isEven,
  };
}

/// One class in the weekly timetable.
class ScheduleEntry {
  const ScheduleEntry({
    required this.id,
    required this.subject,
    required this.startTime,
    required this.endTime,
    required this.lecturer,
    required this.room,
    this.group,
    this.enrolled,
    this.code,
    this.weeks = WeekPattern.every,
  });

  final String id;
  final String subject;

  /// Every week, or only odd or even weeks of the semester.
  final WeekPattern weeks;

  /// The course code, e.g. "EEE3013"; null when none was given.
  final String? code;

  /// The code when there is one, else the subject: short enough for the
  /// week grid and the board's screen.
  String get shortName => switch (code) {
    final c? when c.isNotEmpty => c,
    _ => subject,
  };
  final String startTime;
  final String endTime;
  final String lecturer;
  final String room;
  final String? group;

  /// How many students are registered for this class.
  ///
  /// The occupancy sensor is a PIR: it knows whether anybody is there, never
  /// how many. This is the timetable's number, so the app can say what it
  /// expects without pretending to have counted.
  final int? enrolled;

  ScheduleEntry copyWith({
    String? subject,
    String? startTime,
    String? endTime,
    String? lecturer,
    String? room,
    String? group,
    int? enrolled,
    String? code,
    WeekPattern? weeks,
  }) {
    return ScheduleEntry(
      id: id,
      subject: subject ?? this.subject,
      startTime: startTime ?? this.startTime,
      endTime: endTime ?? this.endTime,
      lecturer: lecturer ?? this.lecturer,
      room: room ?? this.room,
      group: group ?? this.group,
      enrolled: enrolled ?? this.enrolled,
      code: code ?? this.code,
      weeks: weeks ?? this.weeks,
    );
  }
}

/// What a device does, which decides the rules that drive it.
enum DeviceKind {
  light,
  cooling;

  String get label => switch (this) {
    DeviceKind.light => 'Light',
    DeviceKind.cooling => 'Fan / cooling',
  };

  IconData get icon => switch (this) {
    DeviceKind.light => Icons.lightbulb_outline,
    DeviceKind.cooling => Icons.ac_unit_outlined,
  };
}

/// The controller's output terminals a device can be wired to.
///
/// Must match the slot table in the ESP32 firmware. A person picks a slot
/// rather than a raw GPIO number, so a device can never be pointed at a pin
/// the camera or memory is using.
const Map<int, String> outputSlots = {
  1: 'GPIO 39',
  2: 'GPIO 38',
  3: 'GPIO 2',
  4: 'GPIO 40 (relay)',
  5: 'GPIO 14',
};

/// A device wired to one of the board's outputs.
///
/// Whether it is on is the board's to say; see `LabStatus.slots`.
class EquipmentItem {
  const EquipmentItem({
    required this.id,
    required this.name,
    required this.kind,
    required this.slot,
    this.zone = '',
  });

  final String id;
  final String name;
  final DeviceKind kind;

  /// Which [outputSlots] terminal it is wired to.
  final int slot;
  final String zone;

  bool get isLight => kind == DeviceKind.light;

  EquipmentItem copyWith({String? name, String? zone, DeviceKind? kind}) =>
      EquipmentItem(
        id: id,
        name: name ?? this.name,
        kind: kind ?? this.kind,
        slot: slot,
        zone: zone ?? this.zone,
      );
}

/// What a person is allowed to do (spec v2.1, section 6). firestore.rules
/// enforces the same.
///
/// Staff (lecturers and lab staff alike) are stored as "viewer"; accounts
/// made before the two were merged may still say "technician" or
/// "lecturer", and are Staff too.
/// Stored as the name: "viewer" is a lecturer (the stored name is older
/// than the label).
enum UserRole {
  administrator,
  viewer,
  technician,
  student;

  /// Null for a role this app does not know. An unknown role is an error to
  /// show, never a quiet lecturer.
  static UserRole? parse(Object? value) => values.asNameMap()[value];
}

extension UserRoleDisplay on UserRole {
  String get label => switch (this) {
    UserRole.administrator => 'Administrator',
    UserRole.viewer => 'Lecturer',
    UserRole.technician => 'Technician',
    UserRole.student => 'Student',
  };

  String get description => switch (this) {
    UserRole.administrator =>
      'Everything: devices, alarms, classes, people and settings',
    UserRole.viewer =>
      'Sees the lab and camera, books it, reports problems, cancels '
          'their own classes',
    UserRole.technician =>
      'Fixes reported problems and equipment; sees the lab and camera',
    UserRole.student => 'Sees the lab, books it and reports problems',
  };

  /// May operate the lab: devices, alarms, classes. Only an administrator.
  bool get isStaff => this == UserRole.administrator;

  bool get isAdmin => this == UserRole.administrator;

  IconData get icon => switch (this) {
    UserRole.administrator => Icons.shield_outlined,
    UserRole.viewer => Icons.badge_outlined,
    UserRole.technician => Icons.build_outlined,
    UserRole.student => Icons.school_outlined,
  };
}

/// Somebody with access to this laboratory.
class LabUser {
  const LabUser({
    required this.id,
    required this.name,
    required this.email,
    required this.role,
    this.phone = '',
    this.seenNotices = const {},
  });

  final String id;
  final String name;
  final String email;
  final UserRole role;

  /// WhatsApp number, for the notifications that come later.
  final String phone;

  /// Cancellations this person was already told about, on any phone
  /// ("bookingId/start"), so the pop-up never comes back.
  final Set<String> seenNotices;

  LabUser copyWith({
    String? name,
    String? email,
    UserRole? role,
    String? phone,
  }) => LabUser(
    id: id,
    name: name ?? this.name,
    email: email ?? this.email,
    role: role ?? this.role,
    phone: phone ?? this.phone,
    seenNotices: seenNotices,
  );

  /// Initials for the avatar, from the first and last word of the name.
  String get initials {
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty || parts.first.isEmpty) return '?';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return (parts.first[0] + parts.last[0]).toUpperCase();
  }
}
