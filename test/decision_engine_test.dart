import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lab_monitoring_system/logic/decision_engine.dart';
import 'package:lab_monitoring_system/models/lab_models.dart';
import 'package:lab_monitoring_system/state/lab_state.dart';

const engine = DecisionEngine();

const settings = RoomSettings(
  warningTemperatureC: 28,
  vacancyTimeoutMinutes: 10,
  preparationMinutes: 15,
);

EquipmentItem light({bool isOn = false, bool isAutomatic = true}) =>
    EquipmentItem(
      id: 'eq-main-light',
      name: 'Main lighting',
      icon: Icons.lightbulb_outline,
      zone: 'Whole room',
      isOn: isOn,
      isAutomatic: isAutomatic,
      kind: DeviceKind.light,
    );

EquipmentItem cooler({bool isOn = false, bool isAutomatic = true}) =>
    EquipmentItem(
      id: 'eq-cooling',
      name: 'Cooling',
      icon: Icons.ac_unit,
      zone: 'Whole room',
      kind: DeviceKind.cooling,
      isOn: isOn,
      isAutomatic: isAutomatic,
    );

RoomConditions conditions({
  OccupancyState occupancy = OccupancyState.empty,
  int minutesEmpty = 0,
  double temperatureC = 24,
  int lightLux = 150,
  bool smokeDetected = false,
  bool classInProgress = false,
  int minutesUntilNextClass = 180,
}) => RoomConditions(
  occupancy: occupancy,
  minutesEmpty: minutesEmpty,
  temperatureC: temperatureC,
  lightLux: lightLux,
  smokeDetected: smokeDetected,
  classInProgress: classInProgress,
  minutesUntilNextClass: minutesUntilNextClass,
);

void main() {
  group('cooling is judged the same way by every rule', () {
    // The bug this covers: the timetable branch switched cooling on above the
    // comfort floor while the occupancy branch used the warning limit, so a
    // class ending changed the rule applied to an unchanged room.
    test('a class ending does not change what cooling does at 25 C', () {
      const engine = DecisionEngine();

      final during = engine.decide(
        item: cooler(isOn: false),
        conditions: conditions(
          classInProgress: true,
          occupancy: OccupancyState.occupiedActive,
          temperatureC: 25,
        ),
        settings: settings,
      );

      final after = engine.decide(
        item: cooler(isOn: false),
        conditions: conditions(
          occupancy: OccupancyState.occupiedActive,
          temperatureC: 25,
        ),
        settings: settings,
      );

      expect(during.shouldBeOn, after.shouldBeOn);
    });

    test('cooling holds inside the band rather than cycling', () {
      const engine = DecisionEngine();

      // Between the floor and the limit, whatever it was doing continues.
      final wasOn = engine.decide(
        item: cooler(isOn: true),
        conditions: conditions(classInProgress: true, temperatureC: 25),
        settings: settings,
      );
      final wasOff = engine.decide(
        item: cooler(isOn: false),
        conditions: conditions(classInProgress: true, temperatureC: 25),
        settings: settings,
      );

      expect(wasOn.shouldBeOn, isTrue);
      expect(wasOff.shouldBeOn, isFalse);
    });

    test('the limits still decide at the edges', () {
      const engine = DecisionEngine();

      final hot = engine.decide(
        item: cooler(isOn: false),
        conditions: conditions(classInProgress: true, temperatureC: 29),
        settings: settings,
      );
      final cold = engine.decide(
        item: cooler(isOn: true),
        conditions: conditions(classInProgress: true, temperatureC: 21),
        settings: settings,
      );

      expect(hot.shouldBeOn, isTrue);
      expect(cold.shouldBeOn, isFalse);
    });
  });

  group('the lamp does not fight its own light', () {
    // A lamp raises the reading that judges it. With one threshold it lights
    // the room past it, switches off, the room darkens, and it starts again.
    test('a lamp that has brightened the room past the on-threshold stays on', () {
      const engine = DecisionEngine();

      final decision = engine.decide(
        item: light(isOn: true),
        conditions: conditions(
          occupancy: OccupancyState.occupiedActive,
          // Above darkBelowLux but below brightAboveLux: the lamp's own doing.
          lightLux: 400,
        ),
        settings: settings,
      );

      expect(decision.shouldBeOn, isTrue);
    });

    test('real daylight past the off-threshold does switch it off', () {
      const engine = DecisionEngine();

      final decision = engine.decide(
        item: light(isOn: true),
        conditions: conditions(
          occupancy: OccupancyState.occupiedActive,
          lightLux: 900,
        ),
        settings: settings,
      );

      expect(decision.shouldBeOn, isFalse);
    });

    test('a dark room still switches it on', () {
      const engine = DecisionEngine();

      final decision = engine.decide(
        item: light(isOn: false),
        conditions: conditions(
          occupancy: OccupancyState.occupiedActive,
          lightLux: 120,
        ),
        settings: settings,
      );

      expect(decision.shouldBeOn, isTrue);
    });
  });

  group('decision ladder, in the order of Table 4.1', () {
    test('rule 1: smoke beats everything and suspends automatic control', () {
      // A class is on, the room is dark and occupied. Without smoke the light
      // would be switched on by rule 3.
      final decision = engine.decide(
        item: light(isOn: false),
        conditions: conditions(
          smokeDetected: true,
          classInProgress: true,
          occupancy: OccupancyState.occupiedActive,
          lightLux: 50,
        ),
        settings: settings,
      );

      expect(decision.rule, DecisionRule.smoke);
      expect(
        decision.shouldBeOn,
        isFalse,
        reason: 'state is held, not changed',
      );
      expect(decision.reason, contains('suspended'));
    });

    test('rule 2: a manual setting beats the timetable and occupancy', () {
      final decision = engine.decide(
        item: light(isOn: true, isAutomatic: false),
        conditions: conditions(
          classInProgress: true,
          lightLux: 900, // bright enough that automation would switch it off
        ),
        settings: settings,
      );

      expect(decision.rule, DecisionRule.manual);
      expect(decision.shouldBeOn, isTrue);
    });

    test('rule 3: the timetable prepares an empty room before a class', () {
      // Nobody is in the room at all, so rule 4 cannot fire.
      final decision = engine.decide(
        item: cooler(isOn: false),
        conditions: conditions(
          occupancy: OccupancyState.empty,
          minutesEmpty: 40,
          temperatureC: 29,
          minutesUntilNextClass: 10, // inside the 15 minute lead time
        ),
        settings: settings,
      );

      expect(decision.rule, DecisionRule.timetable);
      expect(decision.shouldBeOn, isTrue, reason: 'room is pre-cooled');
      expect(decision.reason, contains('10 minutes'));
    });

    test('rule 3 does not fire when the class is still far away', () {
      final decision = engine.decide(
        item: cooler(isOn: true),
        conditions: conditions(
          occupancy: OccupancyState.empty,
          minutesEmpty: 40,
          temperatureC: 29,
          minutesUntilNextClass: 90,
        ),
        settings: settings,
      );

      expect(decision.rule, DecisionRule.vacancy);
      expect(decision.shouldBeOn, isFalse);
    });

    test('rule 4: a person sitting still keeps the light on', () {
      // This is the claim the whole project rests on. The movement sensor has
      // gone quiet; only the presence sensor still reports.
      final decision = engine.decide(
        item: light(isOn: true),
        conditions: conditions(
          occupancy: OccupancyState.occupiedStill,
          lightLux: 120,
        ),
        settings: settings,
      );

      expect(decision.rule, DecisionRule.occupancy);
      expect(decision.shouldBeOn, isTrue);
      expect(decision.reason, contains('sitting still'));
    });

    test('rule 4: daylight is enough, so the light stays off', () {
      final decision = engine.decide(
        item: light(isOn: false),
        conditions: conditions(
          occupancy: OccupancyState.occupiedActive,
          lightLux: 800,
        ),
        settings: settings,
      );

      expect(decision.rule, DecisionRule.occupancy);
      expect(decision.shouldBeOn, isFalse);
    });

    test('rule 5: empty past the timeout switches everything off', () {
      final decision = engine.decide(
        item: light(isOn: true),
        conditions: conditions(
          occupancy: OccupancyState.empty,
          minutesEmpty: 12, // past the 10 minute limit
          lightLux: 100,
        ),
        settings: settings,
      );

      expect(decision.rule, DecisionRule.vacancy);
      expect(decision.shouldBeOn, isFalse);
    });

    test('a room that has only just emptied is left alone', () {
      final decision = engine.decide(
        item: light(isOn: true),
        conditions: conditions(
          occupancy: OccupancyState.empty,
          minutesEmpty: 3, // still inside the 10 minute limit
          lightLux: 100,
        ),
        settings: settings,
      );

      expect(decision.rule, DecisionRule.unchanged);
      expect(decision.shouldBeOn, isTrue, reason: 'no flapping on and off');
    });
  });

  group('the engine drives the shared state', () {
    test('emptying the room past the timeout switches the devices off', () {
      final lab = LabState();
      lab.setSmokeDetected(false);
      lab.setClassInProgress(false);
      lab.setMinutesUntilNextClass(180);

      lab.setMinutesEmpty(lab.vacancyTimeoutMinutes.round() + 2);

      expect(lab.equipmentOnCount, 0);
    });

    test('a person sitting still keeps the lights on in a dark room', () {
      final lab = LabState();
      // The demo opens with smoke present; clear it so the rule under test
      // is the one deciding.
      lab.setSmokeDetected(false);
      lab.setClassInProgress(false);
      lab.setMinutesUntilNextClass(180);
      lab.setLightLux(120);
      lab.setOccupancy(OccupancyState.occupiedStill);

      final lights = lab.equipment.where((e) => e.isLight);
      expect(lights.every((e) => e.isOn), isTrue);
      expect(lab.activeRule, DecisionRule.occupancy);
    });

    test('a device left on manual is not touched by the engine', () {
      final lab = LabState();
      // The demo opens with smoke present; clear it so the rule under test
      // is the one deciding.
      lab.setSmokeDetected(false);
      final item = lab.equipment.first;

      lab.setEquipmentAutomatic(item, false);
      lab.setEquipmentOn(item, true);

      // Conditions that would otherwise switch everything off.
      lab.setClassInProgress(false);
      lab.setMinutesUntilNextClass(180);
      lab.setMinutesEmpty(60);

      expect(item.isOn, isTrue);
      expect(lab.decisionFor(item).rule, DecisionRule.manual);
    });

    test('raising the smoke flag suspends automation', () {
      final lab = LabState();
      lab.setSmokeDetected(true);

      expect(lab.activeRule, DecisionRule.smoke);
      expect(lab.decisionFor(lab.equipment.first).reason, contains('Smoke'));
    });
  });
}
