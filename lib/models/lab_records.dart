/// The records the lab keeps in the cloud; see docs/data-contract.md.
library;

import '../logic/booking_policy.dart';
import 'lab_status.dart' show GasLevel;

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
    AlertStage.suspected => 'Low',
    AlertStage.confirmed => 'Alarm',
    AlertStage.clear => 'Waiting for a technician',
    AlertStage.dismissed => 'Fixed by itself',
    AlertStage.checked => 'Closed by a technician',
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
    CheckOutcome.real => 'Real problem, dealt with',
    CheckOutcome.falseAlarm => 'No problem found',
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
    this.checkedHow,
    this.level,
    this.raisedBy,
    this.acknowledged = false,
    this.acknowledgedBy,
    this.acknowledgedAt,
    this.report,
    this.demo = false,
    this.emailResult,
    this.whatsappResult,
    this.emailWhy,
    this.whatsappWhy,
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

  /// How the technician checked: "camera", or "person" when someone went in.
  final String? checkedHow;

  /// Low, Medium or High; null for a sensor fault and for old records.
  final GasLevel? level;

  /// The technician who raised it to High (a real problem or fire); null
  /// when the board did, or it never was.
  final String? raisedBy;
  final bool acknowledged;
  final String? acknowledgedBy;
  final DateTime? acknowledgedAt;
  final String? report;
  final bool demo;

  /// What the email and WhatsApp services answered the board: "accepted"
  /// or "failed"; null when nothing was sent on that channel.
  final String? emailResult;
  final String? whatsappResult;

  /// What the service said when it refused, e.g. "404 Your instance has
  /// been Stopped due to non-payment."; null when it did not.
  final String? emailWhy;
  final String? whatsappWhy;

  bool get isLegacy => stage == AlertStage.legacy;

  /// The whole board was offline (an administrator's phone writes these), not
  /// one sensor.
  bool get isOffline => id.startsWith('offline-');

  String get stageLabel => !isOffline
      ? stage.label
      : closedAt == null
      ? 'Offline'
      : 'Back online';

  /// How long until somebody said they were handling it. Worked out here,
  /// never written by a person or by AI.
  Duration? get responseTime {
    final answered = acknowledgedAt;
    if (answered == null) return null;
    final wait = answered.difference(confirmedAt ?? occurredAt);
    return wait.isNegative ? null : wait;
  }
}

/// Days the lab is closed (a public holiday, a break): labs/{lab}/holidays.
@immutable
class Holiday {
  const Holiday({
    required this.id,
    required this.name,
    required this.from,
    required this.to,
  });

  final String id;
  final String name;

  /// The first and last closed day, "2026-11-08", both included.
  final String from;
  final String to;

  static const maxName = 40;

  bool covers(String dayKey) =>
      dayKey.compareTo(from) >= 0 && dayKey.compareTo(to) <= 0;

  /// "8 Nov 2026" or "8 Nov to 10 Nov 2026".
  String get dates {
    String show(String key) {
      final d = DateTime.parse('${key}T00:00:00Z');
      return '${d.day} ${const ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][d.month - 1]}';
    }

    return from == to
        ? '${show(from)} ${from.substring(0, 4)}'
        : '${show(from)} to ${show(to)} ${to.substring(0, 4)}';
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
    this.bookAheadDays = BookingPolicy.daysAhead,
    this.smokeAlarmMv = 1200,
    this.heatAlarmC = 45,
    this.gasRiseMv = 250,
    this.semesterFrom,
    this.semesterTo,
    this.closedWeekdays = const {},
  });

  /// Weekdays the lab is always closed, 0 is Monday ... 6 is Sunday: no
  /// bookings on them.
  final Set<int> closedWeekdays;

  /// The semester, "2026-09-01" to "2026-12-20", both days included. The
  /// timetable repeats every week only between them; null: no dates set,
  /// so it always does.
  final String? semesterFrom;
  final String? semesterTo;

  /// The limits the board keeps to whatever is saved (lab_safety.h), so no
  /// setting can switch an alarm off.
  static const int smokeAlarmMinMv = 900;
  static const int smokeAlarmMaxMv = 4000;
  static const int heatAlarmMinC = 30;

  /// The lowest the AI suggests: 30 is for showing the alarm, and too close
  /// to an ordinary warm room.
  static const int heatAdviceMinC = 35;
  static const int heatAlarmMaxC = 50;
  static const int gasRiseMinMv = 100;
  static const int gasRiseMaxMv = 1000;

  /// No longer used by the board (2026-12-22); kept as it was saved.
  final int gasRiseMv;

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

  /// How many days ahead students and staff may book (administrators any
  /// time). 1 to 30.
  final int bookAheadDays;

  /// Gas above this for 30 seconds is High. Medium and Low lie a fixed step
  /// below it, as on the board (lab_safety.h).
  final int smokeAlarmMv;
  static const int mediumBelowHighMv = 300;
  static const int lowBelowHighMv = 500;
  int get gasLowMv => smokeAlarmMv - lowBelowHighMv;
  int get gasMediumMv => smokeAlarmMv - mediumBelowHighMv;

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
    int? bookAheadDays,
    int? smokeAlarmMv,
    int? heatAlarmC,
    int? gasRiseMv,
    String? semesterFrom,
    String? semesterTo,
    bool noSemester = false,
    Set<int>? closedWeekdays,
  }) => LabSettings(
    name: name ?? this.name,
    building: building ?? this.building,
    roomNumber: roomNumber ?? this.roomNumber,
    vacancyMinutes: vacancyMinutes ?? this.vacancyMinutes,
    preparationMinutes: preparationMinutes ?? this.preparationMinutes,
    openFromMinute: openFromMinute ?? this.openFromMinute,
    openToMinute: openToMinute ?? this.openToMinute,
    bookingLimitMinutes: bookingLimitMinutes ?? this.bookingLimitMinutes,
    bookAheadDays: bookAheadDays ?? this.bookAheadDays,
    smokeAlarmMv: smokeAlarmMv ?? this.smokeAlarmMv,
    heatAlarmC: heatAlarmC ?? this.heatAlarmC,
    gasRiseMv: gasRiseMv ?? this.gasRiseMv,
    semesterFrom: noSemester ? null : semesterFrom ?? this.semesterFrom,
    semesterTo: noSemester ? null : semesterTo ?? this.semesterTo,
    closedWeekdays: closedWeekdays ?? this.closedWeekdays,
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
    this.fixNote,
    this.hasFixPhoto = false,
  });

  final String id;
  final bool fromBoard;

  /// What was done to fix it, and whether a photo of the fix was added.
  final String? fixNote;
  final bool hasFixPhoto;
  final String location;
  final String note;
  final bool open;
  final DateTime createdAt;
  final String? byName;
  final String? fixedBy;
  final bool hasPhoto;
}

/// The board's latest photo, always shown with the time it was taken.
class CameraPhoto {
  const CameraPhoto({required this.bytes, required this.takenAt});

  final Uint8List bytes;
  final DateTime? takenAt;
}
