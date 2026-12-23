/// What the board decided, as it reports it in `labs/{lab}/status/live`.
///
/// The app only shows this: it never works out an alarm or an output itself.
/// The shape is in docs/data-contract.md.
library;

/// [paused]: an alarm a technician closed while the reading was still high.
/// Not an alarm; it ends once the air is normal again (more
/// heat, or gas reaching High, raises a new alarm before that).
enum SafetyLevel { normal, suspected, confirmed, clear, paused }

/// How serious the gas is, as people are told it.
///
/// Told apart by how strong the reading is. Low: shown, nobody is told.
/// Medium: technicians are told in the app. High: above the High level for
/// 30 seconds, too hot, raised by a technician, or a Medium nobody dealt with
/// for 10 minutes; everybody is told by app, email and WhatsApp.
enum GasLevel {
  none,
  low,
  medium,
  high;

  String get label => switch (this) {
    GasLevel.none => 'None',
    GasLevel.low => 'Low',
    GasLevel.medium => 'Medium',
    GasLevel.high => 'High',
  };
}

/// Why an output is on or off, in the board's words.
enum SlotReason {
  safety,
  manual,
  noShow,
  timetable,
  occupancy,
  vacancy,
  waiting,
  noClass,
  unused;

  String get plain => switch (this) {
    SlotReason.safety => 'held by the safety alarm',
    SlotReason.manual => 'switched by hand',
    SlotReason.noShow => 'no one came',
    SlotReason.timetable => 'class or booking',
    SlotReason.occupancy => 'someone is in',
    SlotReason.vacancy => 'room is empty',
    SlotReason.waiting => 'waiting before switching off',
    SlotReason.noClass => 'no class or booking',
    SlotReason.unused => 'not in use',
  };
}

class SlotStatus {
  const SlotStatus({
    required this.on,
    required this.manual,
    required this.reason,
    required this.kind,
    this.heldUntil,
  });

  final bool on;
  final bool manual;
  final SlotReason reason;

  /// "Keep on": the board holds it as set until then, room empty or not.
  final DateTime? heldUntil;

  /// `light`, `cooling` or `none`.
  final String kind;
}

class SafetyStatus {
  const SafetyStatus({
    required this.level,
    this.warmingUp = false,
    this.fault = false,
    this.canCheck = false,
    this.smoke = false,
    this.heat = false,
    this.eventId = '',
    this.gas = GasLevel.none,
    this.canRaise = false,
    this.pausedBy,
  });

  final SafetyLevel level;
  final bool warmingUp;
  final bool fault;

  /// The board will let a technician close the alarm right now.
  final bool canCheck;
  final bool smoke;
  final bool heat;

  /// The alert this state belongs to; empty when there is none.
  final String eventId;

  /// Low, Medium or High.
  final GasLevel gas;

  /// The board will let a technician raise the alarm to High.
  final bool canRaise;

  /// While [SafetyLevel.paused]: the technician who closed it.
  final String? pausedBy;

  /// The alarm holds until a technician closes it, so clear still counts.
  bool get isAlarm =>
      level == SafetyLevel.confirmed || level == SafetyLevel.clear;

  bool get isHigh => isAlarm && gas == GasLevel.high;
}

class DemoStatus {
  const DemoStatus({required this.active, this.until, this.minute = -1});

  final bool active;
  final DateTime? until;

  /// The pretended time of day, or -1 for the real one.
  final int minute;
}

class CommandResult {
  const CommandResult({required this.id, required this.accepted});

  final String id;
  final bool accepted;
}

class LabStatus {
  const LabStatus({
    required this.updatedAt,
    this.safety,
    this.temperatureC,
    this.humidityPercent,
    this.smokeMilliVolts,
    this.occupied,
    this.radarPresent,
    this.slots = const {},
    this.demo = const DemoStatus(active: false),
    this.lastCommands = const {},
    this.cameraUrl,
  });

  /// When the server got it. Null when the document carries no time, which
  /// counts as out of date.
  final DateTime? updatedAt;

  /// Null when the board runs the program from before v2.1, which reported
  /// readings only. Its safety is then unknown, never assumed normal.
  final SafetyStatus? safety;

  final double? temperatureC;
  final double? humidityPercent;
  final int? smokeMilliVolts;
  final bool? occupied;

  /// The radar's own answer: it sees people even when they sit still.
  final bool? radarPresent;
  final Map<int, SlotStatus> slots;
  final DemoStatus demo;
  final Map<String, CommandResult> lastCommands;
  final String? cameraUrl;

  /// Reads the plain map Firestore returns. [toDate] turns a stored timestamp
  /// into a [DateTime], so this model does not depend on the Firestore
  /// package.
  factory LabStatus.fromMap(
    Map<String, dynamic> data, {
    required DateTime? Function(Object?) toDate,
  }) {
    final schema2 = data['schema'] == 2;
    return LabStatus(
      updatedAt: schema2
          ? toDate(data['updatedAt'])
          : toDate(data['recordedAt']),
      safety: schema2 ? _safety(data['safety'], toDate) : null,
      temperatureC: _number(data['temperatureC'])?.toDouble(),
      humidityPercent: _number(data['humidityPercent'])?.toDouble(),
      smokeMilliVolts: _number(data['smokeMilliVolts'])?.toInt(),
      occupied: switch (data['occupied']) {
        final bool value => value,
        _ => null,
      },
      radarPresent: switch (data['radarPresent']) {
        final bool value => value,
        _ => null,
      },
      slots: {
        if (data['slots'] case final Map<dynamic, dynamic> raw)
          for (final entry in raw.entries)
            ?int.tryParse('${entry.key}'): ?_slot(entry.value, toDate),
      },
      demo: switch (data['demo']) {
        {'active': true} && final Map<dynamic, dynamic> raw => DemoStatus(
          active: true,
          until: toDate(raw['until']),
          minute: _number(raw['minute'])?.toInt() ?? -1,
        ),
        _ => const DemoStatus(active: false),
      },
      lastCommands: {
        if (data['lastCommands'] case final Map<dynamic, dynamic> raw)
          for (final entry in raw.entries)
            if (entry.value case {'id': final String id})
              '${entry.key}': CommandResult(
                id: id,
                accepted: (entry.value as Map)['accepted'] == true,
              ),
      },
      cameraUrl: switch (data['cameraUrl']) {
        final String url when url.isNotEmpty => url,
        _ => null,
      },
    );
  }

  static num? _number(Object? value) => value is num ? value : null;

  /// Null for anything unreadable: an unknown state must not look safe.
  static SafetyStatus? _safety(
    Object? raw,
    DateTime? Function(Object?) toDate,
  ) {
    if (raw is! Map) return null;
    final level = SafetyLevel.values.asNameMap()[raw['state']];
    if (level == null) return null;
    final causes = raw['causes'] is List ? raw['causes'] as List : const [];
    return SafetyStatus(
      level: level,
      warmingUp: raw['warmingUp'] == true,
      fault: raw['fault'] == true,
      canCheck: raw['canCheck'] == true,
      smoke: causes.contains('smoke'),
      heat: causes.contains('heat'),
      eventId: raw['eventId'] is String ? raw['eventId'] as String : '',
      gas: GasLevel.values.asNameMap()[raw['level']] ?? _oldLevel(level),
      canRaise: raw['canRaise'] == true,
      pausedBy: switch (raw['pausedBy']) {
        final String name when name.isNotEmpty => name,
        _ => null,
      },
    );
  }

  /// A board from before the three levels: every alarm was told to everyone.
  static GasLevel _oldLevel(SafetyLevel level) => switch (level) {
    SafetyLevel.suspected => GasLevel.low,
    SafetyLevel.confirmed || SafetyLevel.clear => GasLevel.high,
    _ => GasLevel.none,
  };

  static SlotStatus? _slot(Object? raw, DateTime? Function(Object?) toDate) {
    if (raw is! Map || raw['on'] is! bool) return null;
    return SlotStatus(
      on: raw['on'] as bool,
      manual: raw['mode'] == 'manual',
      reason: SlotReason.values.asNameMap()[raw['reason']] ?? SlotReason.unused,
      kind: '${raw['kind']}',
      heldUntil: toDate(raw['heldUntil']),
    );
  }
}
