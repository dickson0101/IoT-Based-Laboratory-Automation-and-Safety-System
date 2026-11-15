import 'package:flutter/foundation.dart';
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

/// A single sensor reading shown on the dashboard.
class SensorReading {
  const SensorReading({
    required this.label,
    required this.value,
    required this.unit,
    required this.icon,
    required this.status,
    this.detail,
  });

  final String label;
  final String value;
  final String unit;
  final IconData icon;
  final StatusLevel status;
  final String? detail;
}

/// One entry in the mock teaching timetable.
class ScheduleEntry {
  const ScheduleEntry({
    required this.id,
    required this.subject,
    required this.startTime,
    required this.endTime,
    required this.lecturer,
    required this.room,
    required this.status,
    this.group,
    this.enrolled,
  });

  final String id;
  final String subject;
  final String startTime;
  final String endTime;
  final String lecturer;
  final String room;
  final ScheduleStatus status;
  final String? group;

  /// How many students are registered for this class.
  ///
  /// The occupancy sensor is a PIR: it knows whether anybody is there, never
  /// how many. This is the timetable's number, so the app can say what it
  /// expects without pretending to have counted.
  final int? enrolled;

  String get timeRange => '$startTime - $endTime';

  ScheduleEntry copyWith({
    String? subject,
    String? startTime,
    String? endTime,
    String? lecturer,
    String? room,
    ScheduleStatus? status,
    String? group,
    int? enrolled,
  }) {
    return ScheduleEntry(
      id: id,
      subject: subject ?? this.subject,
      startTime: startTime ?? this.startTime,
      endTime: endTime ?? this.endTime,
      lecturer: lecturer ?? this.lecturer,
      room: room ?? this.room,
      status: status ?? this.status,
      group: group ?? this.group,
      enrolled: enrolled ?? this.enrolled,
    );
  }
}

enum ScheduleStatus { ongoing, upcoming, completed }

extension ScheduleStatusDisplay on ScheduleStatus {
  String get label => switch (this) {
    ScheduleStatus.ongoing => 'Ongoing',
    ScheduleStatus.upcoming => 'Upcoming',
    ScheduleStatus.completed => 'Completed',
  };

  StatusLevel get level => switch (this) {
    ScheduleStatus.ongoing => StatusLevel.normal,
    ScheduleStatus.upcoming => StatusLevel.warning,
    ScheduleStatus.completed => StatusLevel.offline,
  };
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
  5: 'GPIO 3',
};

/// A controllable piece of laboratory equipment.
class EquipmentItem {
  EquipmentItem({
    required this.id,
    required this.name,
    required this.icon,
    required this.zone,
    required this.isOn,
    required this.isAutomatic,
    required this.kind,
    this.slot,
    this.setPoint,
  });

  final String id;
  final String name;
  final IconData icon;
  final String zone;
  bool isOn;
  bool isAutomatic;
  final DeviceKind kind;

  /// Which [outputSlots] terminal it is wired to; null for a device that only
  /// exists in the app and has no hardware behind it.
  final int? slot;
  double? setPoint;

  bool get isLight => kind == DeviceKind.light;

  String get modeLabel => isAutomatic ? 'Automatic' : 'Manual';
  String get stateLabel => isOn ? 'On' : 'Off';
}

enum AlertCategory { safety, temperature, connectivity }

extension AlertCategoryDisplay on AlertCategory {
  String get label => switch (this) {
    AlertCategory.safety => 'Safety',
    AlertCategory.temperature => 'Temperature',
    AlertCategory.connectivity => 'Connectivity',
  };
}

/// A mock alert record shown in the alert centre.
class AlertItem {
  AlertItem({
    required this.id,
    required this.title,
    required this.description,
    required this.category,
    required this.level,
    required this.lab,
    required this.timestamp,
    required this.reading,
    this.acknowledged = false,
    this.resolved = false,
    this.createdAt,
    this.acknowledgedBy,
  });

  /// When it was raised; null for the built-in demo alerts.
  final DateTime? createdAt;

  final String id;
  final String title;
  final String description;
  final AlertCategory category;
  final StatusLevel level;
  final String lab;
  final String timestamp;
  final String reading;
  bool acknowledged;

  /// True once the reading that raised it is back to normal.
  bool resolved;

  /// Who took ownership of this alert, once someone has.
  String? acknowledgedBy;

  String get statusLabel {
    if (resolved) return 'Resolved';
    return acknowledged ? 'Acknowledged' : 'Active';
  }

  IconData get icon => switch (category) {
    AlertCategory.safety => Icons.local_fire_department_outlined,
    AlertCategory.temperature => Icons.thermostat_outlined,
    AlertCategory.connectivity => Icons.wifi_off_outlined,
  };
}

/// One line of the mock system action log.
class LogEntry {
  const LogEntry({
    required this.time,
    required this.message,
    required this.icon,
  });

  final String time;
  final String message;
  final IconData icon;
}

/// A single bar in the simple trend presentation on the history screen.
class TrendPoint {
  const TrendPoint({
    required this.label,
    required this.temperature,
    required this.occupancy,
  });

  final String label;
  final double temperature;
  final int occupancy;
}

/// How the camera itself is doing, independent of what it is showing.
enum CameraState { live, reconnecting, offline }

extension CameraStateDisplay on CameraState {
  String get label => switch (this) {
    CameraState.live => 'Live',
    CameraState.reconnecting => 'Reconnecting',
    CameraState.offline => 'Offline',
  };

  StatusLevel get level => switch (this) {
    CameraState.live => StatusLevel.normal,
    CameraState.reconnecting => StatusLevel.warning,
    CameraState.offline => StatusLevel.offline,
  };
}

/// One camera mounted in the laboratory.
///
/// The board sends a still photo every few seconds rather than video: what
/// the lens covers, how fresh the last frame is, and whether the board is
/// still reporting. That is enough for the job the camera exists to do, which
/// is letting somebody confirm an alert is real before they walk over.
class CameraFeed {
  const CameraFeed({
    required this.id,
    required this.name,
    required this.zone,
    required this.state,
    required this.lastFrame,
    required this.resolution,
    required this.framesPerSecond,
    this.snapshot,
  });

  final String id;
  final String name;

  /// What the lens covers, in the room's own words.
  final String zone;

  final CameraState state;

  /// How long ago the last frame arrived, e.g. "2s ago".
  final String lastFrame;

  final String resolution;
  final int framesPerSecond;

  /// The latest JPEG from the board; null until the first photo arrives.
  final Uint8List? snapshot;

  bool get isLive => state == CameraState.live;
}

/// What a person is allowed to do.
///
/// The distinction that matters for this system is who may take manual control
/// of equipment and change safety thresholds. A technician watches and
/// acknowledges; an administrator also operates the room.
enum UserRole { administrator, technician, viewer }

extension UserRoleDisplay on UserRole {
  String get label => switch (this) {
    UserRole.administrator => 'Administrator',
    UserRole.technician => 'Technician',
    UserRole.viewer => 'Lecturer',
  };

  String get description => switch (this) {
    UserRole.administrator =>
      'Full control: operates equipment and edits thresholds',
    UserRole.technician => 'Acknowledges alerts and views every reading',
    UserRole.viewer => 'Read-only access to readings and schedule',
  };

  /// Only an administrator may override the room.
  bool get canControlEquipment => this == UserRole.administrator;

  /// Viewers cannot take ownership of an alert.
  bool get canAcknowledge => this != UserRole.viewer;

  /// Adding, editing, and removing accounts is an administrator's job.
  bool get canManagePeople => this == UserRole.administrator;

  /// Editing the room's own details, likewise.
  bool get canEditLaboratory => this == UserRole.administrator;

  IconData get icon => switch (this) {
    UserRole.administrator => Icons.shield_outlined,
    UserRole.technician => Icons.build_outlined,
    UserRole.viewer => Icons.visibility_outlined,
  };

  /// Who may be picked as the lecturer on a timetable entry.
  ///
  /// Lecturers only need to read the room, so they are seeded as viewers;
  /// picking from the roster beats typing a name that nothing validates.
  bool get teaches => this == UserRole.viewer;
}

/// Somebody with access to this laboratory.
class LabUser {
  LabUser({
    required this.id,
    required this.name,
    required this.email,
    required this.role,
    this.phone = '',
    this.isSignedIn = false,
    this.notifyByEmail = true,
    this.notifyByWhatsApp = false,
  });

  final String id;
  String name;
  String email;
  UserRole role;

  /// WhatsApp number. Empty when the person has not given one, in which case
  /// they cannot be reached that way.
  String phone;

  /// Which channels this person wants alerts on. Held per person because a
  /// single shared contact cannot say who was told.
  bool notifyByEmail;
  bool notifyByWhatsApp;

  bool get canReceiveWhatsApp => phone.trim().isNotEmpty;

  /// The one account currently using the app.
  bool isSignedIn;

  /// Initials for the avatar, from the first and last word of the name.
  String get initials {
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty || parts.first.isEmpty) return '?';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return (parts.first[0] + parts.last[0]).toUpperCase();
  }
}

/// The room this installation is monitoring.
///
/// Editable because one build of the app is meant to be pointed at whichever
/// laboratory it is installed in, rather than shipping a hardcoded room.
class LabProfile {
  LabProfile({
    required this.name,
    required this.building,
    required this.roomNumber,
    required this.maxCapacity,
    required this.controller,
  });

  String name;
  String building;
  String roomNumber;

  /// Fixed by the occupancy sensor's coverage, not an editable preference.
  final int maxCapacity;

  /// One board is in scope for this project, so its name is not editable
  /// either. Both stay visible because an administrator still needs to read
  /// them; they are simply not theirs to change.
  final String controller;
}
