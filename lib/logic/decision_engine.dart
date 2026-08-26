import '../models/lab_models.dart';

/// How the room reads to the occupancy sensors.
///
/// The middle state is the point of the whole design: the movement sensor has
/// gone quiet, but the presence sensor still finds somebody, so the room is
/// held as occupied instead of dropping back to empty.
enum OccupancyState { empty, occupiedActive, occupiedStill }

extension OccupancyStateInfo on OccupancyState {
  String get label => switch (this) {
    OccupancyState.empty => 'Empty',
    OccupancyState.occupiedActive => 'Occupied (movement)',
    OccupancyState.occupiedStill => 'Occupied (presence)',
  };

  bool get isOccupied => this != OccupancyState.empty;
}

/// The rule that decided a device's state, in priority order.
///
/// These match the five questions in Table 4.1 of the report.
enum DecisionRule { smoke, manual, timetable, occupancy, vacancy, unchanged }

extension DecisionRuleInfo on DecisionRule {
  /// Position in the ladder. Zero means no rule applied.
  int get order => switch (this) {
    DecisionRule.smoke => 1,
    DecisionRule.manual => 2,
    DecisionRule.timetable => 3,
    DecisionRule.occupancy => 4,
    DecisionRule.vacancy => 5,
    DecisionRule.unchanged => 0,
  };

  String get label => switch (this) {
    DecisionRule.smoke => 'Safety',
    DecisionRule.manual => 'Manual',
    DecisionRule.timetable => 'Timetable',
    DecisionRule.occupancy => 'Occupancy',
    DecisionRule.vacancy => 'Vacancy',
    DecisionRule.unchanged => 'Holding',
  };
}

/// Everything the engine is allowed to look at.
class RoomConditions {
  const RoomConditions({
    required this.occupancy,
    required this.minutesEmpty,
    required this.temperatureC,
    required this.lightLux,
    required this.smokeDetected,
    required this.classInProgress,
    required this.minutesUntilNextClass,
  });

  final OccupancyState occupancy;

  /// How long the room has read as empty. Only meaningful when [occupancy]
  /// is [OccupancyState.empty].
  final int minutesEmpty;

  final double temperatureC;
  final int lightLux;
  final bool smokeDetected;
  final bool classInProgress;

  /// Minutes until the next booked class begins.
  final int minutesUntilNextClass;
}

/// The values an administrator can change from the settings screen.
class RoomSettings {
  const RoomSettings({
    required this.warningTemperatureC,
    required this.vacancyTimeoutMinutes,
    required this.preparationMinutes,
    this.comfortLowC = 22.0,
    this.darkBelowLux = 300,
    this.brightAboveLux = 500,
  });

  final double warningTemperatureC;
  final double vacancyTimeoutMinutes;
  final double preparationMinutes;

  /// Cooling switches off again below this. Having a gap between the two
  /// numbers stops the cooling flicking on and off around a single value.
  final double comfortLowC;

  /// Below this reading the room needs the lamp on.
  final int darkBelowLux;

  /// Above this reading the lamp can go off again.
  ///
  /// Deliberately higher than [darkBelowLux], because a lamp changes the very
  /// reading that decided to switch it on. With one threshold the lamp lights
  /// the room past it, switches off, the room darkens, and it starts again.
  final int brightAboveLux;
}

/// Whether the lamp should be on, given what it is doing now.
///
/// Two thresholds rather than one: a lamp raises the light level it is judged
/// by, so a single value makes it oscillate.
bool _lampShouldBeOn({
  required bool isOn,
  required int lux,
  required RoomSettings settings,
}) {
  if (lux < settings.darkBelowLux) return true;
  if (lux > settings.brightAboveLux) return false;
  // Between the two, leave it as it is.
  return isOn;
}

/// Whether cooling should be on, given the room temperature.
///
/// Shared by every rule that decides cooling, so a class ending does not
/// silently change how the same device is judged.
bool _coolingShouldBeOn({
  required bool isOn,
  required double temperatureC,
  required RoomSettings settings,
}) {
  if (temperatureC >= settings.warningTemperatureC) return true;
  if (temperatureC <= settings.comfortLowC) return false;
  // Inside the target band, hold. This is the gap that stops the compressor
  // cycling around a single value.
  return isOn;
}

/// What the engine decided for one device, and why.
class Decision {
  const Decision({
    required this.shouldBeOn,
    required this.rule,
    required this.reason,
  });

  final bool shouldBeOn;
  final DecisionRule rule;

  /// A sentence an administrator can read, so the state of a device can
  /// always be explained.
  final String reason;
}

/// Works out what one device should be doing.
///
/// The five questions are asked in a fixed order and the first one that
/// applies decides the outcome; the rest are not asked. The order is what
/// makes the system predictable: safety first, then a person's own choice,
/// then the timetable, then live occupancy, then how long the room has been
/// empty.
///
/// The timetable is asked before live occupancy on purpose. It is the only
/// input that can act before anybody arrives, because an occupancy sensor can
/// only react to somebody who is already in the room.
class DecisionEngine {
  const DecisionEngine();

  Decision decide({
    required EquipmentItem item,
    required RoomConditions conditions,
    required RoomSettings settings,
  }) {
    final isLight = item.id.contains('light');
    final temp = conditions.temperatureC.toStringAsFixed(1);

    // 1. Safety. No saving is worth ignoring smoke, so automatic control
    //    stops and the device is left as it is for a person to deal with.
    if (conditions.smokeDetected) {
      return Decision(
        shouldBeOn: item.isOn,
        rule: DecisionRule.smoke,
        reason:
            'Smoke alert active. Automatic control is suspended until the '
            'alert is cleared.',
      );
    }

    // 2. The administrator's own choice. A system that overrules the user is
    //    a system the user switches off.
    if (!item.isAutomatic) {
      return Decision(
        shouldBeOn: item.isOn,
        rule: DecisionRule.manual,
        reason:
            'Set by hand to ${item.isOn ? 'on' : 'off'}. Automatic control '
            'will not change it.',
      );
    }

    // 3. The timetable.
    final startingSoon =
        !conditions.classInProgress &&
        conditions.minutesUntilNextClass >= 0 &&
        conditions.minutesUntilNextClass <= settings.preparationMinutes;

    if (conditions.classInProgress || startingSoon) {
      final why = conditions.classInProgress
          ? 'A class is in progress.'
          : 'A class starts in ${conditions.minutesUntilNextClass} minutes.';

      if (isLight) {
        final on = _lampShouldBeOn(
          isOn: item.isOn,
          lux: conditions.lightLux,
          settings: settings,
        );
        return Decision(
          shouldBeOn: on,
          rule: DecisionRule.timetable,
          reason: on
              ? '$why The room is dark at ${conditions.lightLux} lux.'
              : '$why Daylight is enough at ${conditions.lightLux} lux.',
        );
      }

      final on = _coolingShouldBeOn(
        isOn: item.isOn,
        temperatureC: conditions.temperatureC,
        settings: settings,
      );
      final limit = settings.warningTemperatureC.toStringAsFixed(0);
      final floor = settings.comfortLowC.toStringAsFixed(0);
      return Decision(
        shouldBeOn: on,
        rule: DecisionRule.timetable,
        reason: conditions.temperatureC >= settings.warningTemperatureC
            ? '$why Cooling is on: $temp C is at or above the $limit C limit.'
            : conditions.temperatureC <= settings.comfortLowC
            ? '$why The room is already cool at $temp C, below the $floor C '
                  'floor.'
            : '$why $temp C is inside the target range, so cooling is left as '
                  'it is.',
      );
    }

    // 4. Live occupancy. Somebody is here, but no class is booked.
    if (conditions.occupancy.isOccupied) {
      final held = conditions.occupancy == OccupancyState.occupiedStill;
      final how = held
          ? 'The presence sensor still finds somebody sitting still'
          : 'The movement sensor reports somebody in the room';

      if (isLight) {
        final on = _lampShouldBeOn(
          isOn: item.isOn,
          lux: conditions.lightLux,
          settings: settings,
        );
        return Decision(
          shouldBeOn: on,
          rule: DecisionRule.occupancy,
          reason: on
              ? '$how, and the room is dark at ${conditions.lightLux} lux.'
              : '$how, but daylight is enough at ${conditions.lightLux} lux.',
        );
      }

      final tooWarm = conditions.temperatureC >= settings.warningTemperatureC;
      final coolEnough = conditions.temperatureC <= settings.comfortLowC;
      final limit = settings.warningTemperatureC.toStringAsFixed(0);
      final floor = settings.comfortLowC.toStringAsFixed(0);

      return Decision(
        shouldBeOn: _coolingShouldBeOn(
          isOn: item.isOn,
          temperatureC: conditions.temperatureC,
          settings: settings,
        ),
        rule: DecisionRule.occupancy,
        reason: tooWarm
            ? '$how, and $temp C is at or above the $limit C limit.'
            : coolEnough
            ? '$how, and $temp C is below the $floor C comfort floor.'
            : '$how. $temp C is inside the target range, so cooling is left '
                  'as it is.',
      );
    }

    // 5. Empty for long enough. Only now is it safe to switch everything off.
    final timeout = settings.vacancyTimeoutMinutes.toStringAsFixed(0);
    if (conditions.minutesEmpty >= settings.vacancyTimeoutMinutes) {
      return Decision(
        shouldBeOn: false,
        rule: DecisionRule.vacancy,
        reason:
            'The room has been empty for ${conditions.minutesEmpty} minutes, '
            'past the $timeout-minute limit.',
      );
    }

    // Nothing applied. The room has only just emptied, so the device is left
    // alone rather than switching off the moment somebody steps out.
    return Decision(
      shouldBeOn: item.isOn,
      rule: DecisionRule.unchanged,
      reason:
          'Empty for ${conditions.minutesEmpty} of $timeout minutes. Waiting '
          'before switching off.',
    );
  }
}
