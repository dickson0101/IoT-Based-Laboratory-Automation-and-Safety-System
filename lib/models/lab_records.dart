/// The records the lab keeps in the cloud; see docs/data-contract.md.
library;

import 'package:flutter/foundation.dart';

enum AlertCategory {
  safety,
  temperature,
  connectivity;

  String get label => switch (this) {
    AlertCategory.safety => 'Safety',
    AlertCategory.temperature => 'Temperature',
    AlertCategory.connectivity => 'Sensor',
  };
}

/// How far an event has got. Only the board moves it along.
enum AlertStage {
  suspected,
  confirmed,
  clear,
  dismissed,
  checked,
  fault,
  recovered,

  /// A record from before v2.1, which is history only.
  legacy;

  String get label => switch (this) {
    AlertStage.suspected => 'Possible',
    AlertStage.confirmed => 'Alarm',
    AlertStage.clear => 'Waiting for room check',
    AlertStage.dismissed => 'Cleared by itself',
    AlertStage.checked => 'Room checked',
    AlertStage.fault => 'Not working',
    AlertStage.recovered => 'Working again',
    AlertStage.legacy => 'Old record',
  };
}

enum CheckOutcome {
  real,
  falseAlarm,
  test;

  /// The value stored in the cloud.
  String get code => switch (this) {
    CheckOutcome.real => 'real',
    CheckOutcome.falseAlarm => 'false',
    CheckOutcome.test => 'test',
  };

  String get label => switch (this) {
    CheckOutcome.real => 'Real danger',
    CheckOutcome.falseAlarm => 'False alarm',
    CheckOutcome.test => 'Test',
  };

  static CheckOutcome? fromCode(Object? code) => switch (code) {
    'real' => CheckOutcome.real,
    'false' => CheckOutcome.falseAlarm,
    'test' => CheckOutcome.test,
    _ => null,
  };
}

class AlertItem {
  const AlertItem({
    required this.id,
    required this.title,
    required this.category,
    required this.stage,
    required this.occurredAt,
    this.receivedAt,
    this.confirmedAt,
    this.clearedAt,
    this.closedAt,
    this.smokeMilliVolts,
    this.temperatureC,
    this.outcome,
    this.checkedBy,
    this.acknowledged = false,
    this.acknowledgedBy,
    this.acknowledgedAt,
    this.report,
    this.demo = false,
    this.emailResult,
    this.whatsappResult,
  });

  final String id;
  final String title;
  final AlertCategory category;
  final AlertStage stage;

  /// The board's clock.
  final DateTime occurredAt;

  /// The server's clock. Later than [occurredAt] when the board was offline.
  final DateTime? receivedAt;
  final DateTime? confirmedAt;
  final DateTime? clearedAt;
  final DateTime? closedAt;
  final int? smokeMilliVolts;
  final double? temperatureC;
  final CheckOutcome? outcome;
  final String? checkedBy;
  final bool acknowledged;
  final String? acknowledgedBy;
  final DateTime? acknowledgedAt;
  final String? report;
  final bool demo;

  /// What the email and WhatsApp services answered the board: "accepted"
  /// or "failed"; null when nothing was sent on that channel.
  final String? emailResult;
  final String? whatsappResult;

  bool get isLegacy => stage == AlertStage.legacy;

  /// How long until somebody said they were handling it. Worked out here,
  /// never written by a person or by AI.
  Duration? get responseTime {
    final answered = acknowledgedAt;
    if (answered == null) return null;
    final wait = answered.difference(confirmedAt ?? occurredAt);
    return wait.isNegative ? null : wait;
  }
}

/// One of the laboratory's settings documents.
@immutable
class LabSettings {
  const LabSettings({
    this.name = '',
    this.building = '',
    this.roomNumber = '',
    this.vacancyMinutes = 15,
    this.preparationMinutes = 15,
    this.openFromMinute = 8 * 60,
    this.openToMinute = 18 * 60,
    this.bookingLimitMinutes = 120,
    this.smokeAlarmMv = 1200,
    this.heatAlarmC = 45,
    this.semesterFrom,
    this.semesterTo,
  });

  /// The semester, "2026-09-01" to "2026-12-20", both days included. The
  /// timetable repeats every week only between them; null: no dates set,
  /// so it always does.
  final String? semesterFrom;
  final String? semesterTo;

  /// Whether the weekly timetable applies on [dayKey] ("2026-12-02").
  bool inSemester(String dayKey) {
    final from = semesterFrom;
    final to = semesterTo;
    if (from != null && dayKey.compareTo(from) < 0) return false;
    if (to != null && dayKey.compareTo(to) > 0) return false;
    return true;
  }

  /// The limits the board keeps to whatever is saved (lab_safety.h), so no
  /// setting can switch an alarm off.
  static const int smokeAlarmMinMv = 900;
  static const int smokeAlarmMaxMv = 2000;
  static const int heatAlarmMinC = 35;
  static const int heatAlarmMaxC = 50;

  final String name;
  final String building;
  final String roomNumber;

  /// The defaults are the board's own.
  final int vacancyMinutes;
  final int preparationMinutes;

  /// When the lab can be booked.
  final int openFromMinute;
  final int openToMinute;

  /// How much one person may book for one day without approval. 0: no limit.
  final int bookingLimitMinutes;

  /// Smoke above this for 5 seconds is "possible smoke"; 30 seconds more,
  /// or 800 mV higher, is the alarm. Clean again is 200 mV below it.
  final int smokeAlarmMv;

  /// A room this hot for 10 seconds is the alarm; it clears 5 degrees lower.
  final int heatAlarmC;

  String get title => name.isEmpty ? 'Laboratory' : name;

  LabSettings copyWith({
    String? name,
    String? building,
    String? roomNumber,
    int? vacancyMinutes,
    int? preparationMinutes,
    int? openFromMinute,
    int? openToMinute,
    int? bookingLimitMinutes,
    int? smokeAlarmMv,
    int? heatAlarmC,
    String? semesterFrom,
    String? semesterTo,
    bool noSemester = false,
  }) => LabSettings(
    name: name ?? this.name,
    building: building ?? this.building,
    roomNumber: roomNumber ?? this.roomNumber,
    vacancyMinutes: vacancyMinutes ?? this.vacancyMinutes,
    preparationMinutes: preparationMinutes ?? this.preparationMinutes,
    openFromMinute: openFromMinute ?? this.openFromMinute,
    openToMinute: openToMinute ?? this.openToMinute,
    bookingLimitMinutes: bookingLimitMinutes ?? this.bookingLimitMinutes,
    smokeAlarmMv: smokeAlarmMv ?? this.smokeAlarmMv,
    heatAlarmC: heatAlarmC ?? this.heatAlarmC,
    semesterFrom: noSemester ? null : semesterFrom ?? this.semesterFrom,
    semesterTo: noSemester ? null : semesterTo ?? this.semesterTo,
  );
}

/// Something in the lab that needs repair or a look.
class HealthItem {
  const HealthItem({
    required this.id,
    required this.fromBoard,
    required this.location,
    required this.note,
    required this.open,
    required this.createdAt,
    this.byName,
    this.fixedBy,
    this.hasPhoto = false,
  });

  final String id;
  final bool fromBoard;
  final String location;
  final String note;
  final bool open;
  final DateTime createdAt;
  final String? byName;
  final String? fixedBy;
  final bool hasPhoto;
}

enum AttendanceResult {
  /// A class nobody came to. Final.
  noShow,

  /// A booking nobody had come to after 15 minutes.
  notArrived,

  /// Somebody then came: that booking was late.
  arrived,
}

/// Who came to a class or booking, as the board recorded it.
class AttendanceItem {
  const AttendanceItem({
    required this.id,
    required this.title,
    required this.date,
    required this.start,
    required this.end,
    this.sessionId = '',
    this.result = AttendanceResult.noShow,
    this.demo = false,
  });

  final String id;
  final String sessionId;
  final AttendanceResult result;
  final String title;
  final String date;
  final int start;
  final int end;
  final bool demo;
}

/// The board's latest photo, always shown with the time it was taken.
class CameraPhoto {
  const CameraPhoto({required this.bytes, required this.takenAt});

  final Uint8List bytes;
  final DateTime? takenAt;
}
