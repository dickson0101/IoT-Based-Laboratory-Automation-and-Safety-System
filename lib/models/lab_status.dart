/// What the board decided, as it reports it in `labs/{lab}/status/live`.
///
/// The app only shows this: it never works out an alarm or an output itself.
/// The shape is in docs/data-contract.md.
library;

enum SafetyLevel { normal, suspected, confirmed, clear }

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
  });

  final bool on;
  final bool manual;
  final SlotReason reason;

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
  });

  final SafetyLevel level;
  final bool warmingUp;
  final bool fault;

  /// The board will accept a room check right now.
  final bool canCheck;
  final bool smoke;
  final bool heat;

  /// The alert this state belongs to; empty when there is none.
  final String eventId;

  /// The alarm holds until somebody checks the room, so clear still counts.
  bool get isAlarm =>
      level == SafetyLevel.confirmed || level == SafetyLevel.clear;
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
    this.lightLux,
    this.smokeMilliVolts,
    this.occupied,
    this.radarPresent,
    this.pirMotion,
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
  final double? lightLux;
  final int? smokeMilliVolts;
  final bool? occupied;

  /// The two halves of [occupied], shown apart so each sensor can be seen
  /// working: the radar sees people even sitting still, the PIR only
  /// movement.
  final bool? radarPresent;
  final bool? pirMotion;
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
      safety: schema2 ? _safety(data['safety']) : null,
      temperatureC: _number(data['temperatureC'])?.toDouble(),
      humidityPercent: _number(data['humidityPercent'])?.toDouble(),
      lightLux: _number(data['lightLux'])?.toDouble(),
      smokeMilliVolts: _number(data['smokeMilliVolts'])?.toInt(),
      occupied: switch (data['occupied']) {
        final bool value => value,
        _ => null,
      },
      radarPresent: switch (data['radarPresent']) {
        final bool value => value,
        _ => null,
      },
      pirMotion: switch (data['pirMotion']) {
        final bool value => value,
        _ => null,
      },
      slots: {
        if (data['slots'] case final Map<dynamic, dynamic> raw)
          for (final entry in raw.entries)
            ?int.tryParse('${entry.key}'): ?_slot(entry.value),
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
  static SafetyStatus? _safety(Object? raw) {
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
    );
  }

  static SlotStatus? _slot(Object? raw) {
    if (raw is! Map || raw['on'] is! bool) return null;
    return SlotStatus(
      on: raw['on'] as bool,
      manual: raw['mode'] == 'manual',
      reason: SlotReason.values.asNameMap()[raw['reason']] ?? SlotReason.unused,
      kind: '${raw['kind']}',
    );
  }
}
