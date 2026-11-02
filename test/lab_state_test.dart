import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lab_monitoring_system/logic/decision_engine.dart';
import 'package:lab_monitoring_system/logic/environment_score.dart';
import 'package:lab_monitoring_system/models/lab_models.dart';
import 'package:lab_monitoring_system/state/lab_state.dart';

void main() {
  group('LabState', () {
    test('acknowledging one alert lowers the active count', () {
      final lab = LabState();
      final before = lab.activeAlertCount;
      final target = lab.alerts.firstWhere(
        (a) => !a.acknowledged && !a.resolved,
      );

      lab.acknowledgeAlert(target);

      expect(lab.activeAlertCount, before - 1);
      // Acknowledging records which colleague took it, which is the whole
      // point of the action.
      expect(target.acknowledgedBy, lab.currentUser.name);
    });

    test('acknowledging records whoever is signed in', () {
      final lab = LabState();
      final other = lab.users.firstWhere((u) => !u.isSignedIn);
      lab.signInAs(other);

      final target = lab.alerts.firstWhere(
        (a) => !a.acknowledged && !a.resolved,
      );
      lab.acknowledgeAlert(target);

      expect(target.acknowledgedBy, other.name);
    });

    test('the signed-in account cannot be removed', () {
      final lab = LabState();
      final me = lab.currentUser;

      expect(lab.removeUser(me), isFalse);
      expect(lab.users, contains(me));
    });

    test('adding a person makes them available to sign in as', () {
      final lab = LabState();
      final before = lab.users.length;

      lab.addUser(
        name: 'Chan Wei',
        email: 'wei@university.edu',
        role: UserRole.technician,
      );

      expect(lab.users.length, before + 1);
      final added = lab.users.last;
      lab.signInAs(added);
      expect(lab.currentUser.name, 'Chan Wei');
    });

    test('a viewer may not operate equipment', () {
      final lab = LabState();
      final viewer = lab.users.firstWhere((u) => u.role == UserRole.viewer);
      lab.signInAs(viewer);

      expect(lab.canControl, isFalse);
      expect(lab.canAcknowledge, isFalse);
    });

    test('editing the laboratory changes what the app reports', () {
      final lab = LabState();

      final fixedCapacity = lab.lab.maxCapacity;

      lab.saveLabProfile(
        name: 'Physics Lab A-01',
        building: 'Block A, Level 1',
        roomNumber: 'A-01',
      );

      expect(lab.lab.name, 'Physics Lab A-01');
      // Capacity is the sensor's, not the administrator's, so it is untouched.
      expect(lab.lab.maxCapacity, fixedCapacity);
    });

    test('capacity and controller are not the administrator\'s to change', () {
      final lab = LabState();
      final capacity = lab.lab.maxCapacity;
      final controller = lab.lab.controller;

      lab.saveLabProfile(
        name: 'Renamed',
        building: 'Elsewhere',
        roomNumber: 'X-01',
      );

      // Both are fixed by the hardware, so renaming the room leaves them.
      expect(lab.lab.maxCapacity, capacity);
      expect(lab.lab.controller, controller);
    });

    test('only an administrator may manage people or the laboratory', () {
      final lab = LabState();
      expect(lab.canManagePeople, isTrue);

      final tech = lab.users.firstWhere((u) => u.role == UserRole.technician);
      lab.signInAs(tech);

      expect(lab.canManagePeople, isFalse);
      expect(lab.canEditLaboratory, isFalse);
      // A technician can still take ownership of an alert.
      expect(lab.canAcknowledge, isTrue);
    });

    test('lecturers come from the staff roster', () {
      final lab = LabState();

      expect(lab.teachingStaff, isNotEmpty);
      expect(lab.teachingStaff.every((u) => u.role == UserRole.viewer), isTrue);
    });

    test('a person without a number cannot be sent WhatsApp', () {
      final lab = LabState();
      final lecturer = lab.users.firstWhere((u) => u.phone.isEmpty);

      lab.setUserChannels(lecturer, whatsApp: true);

      // Asking for it does not make the channel reachable.
      expect(lecturer.notifyByWhatsApp, isFalse);
    });

    test('clearing a number turns its WhatsApp alerts off', () {
      final lab = LabState();
      final withPhone = lab.users.firstWhere((u) => u.canReceiveWhatsApp);
      expect(withPhone.notifyByWhatsApp, isTrue);

      lab.updateUser(withPhone, phone: '');

      expect(withPhone.notifyByWhatsApp, isFalse);
    });

    test('the offline grace period is configurable', () {
      final lab = LabState();

      lab.setOfflineGraceMinutes(12);

      expect(lab.offlineGraceMinutes, 12);
    });

    test('only an administrator can switch account', () {
      final lab = LabState();
      final tech = lab.users.firstWhere((u) => u.role == UserRole.technician);

      expect(lab.signInAs(tech), isTrue);
      expect(lab.currentUser.name, tech.name);

      // A technician cannot then assume anybody else's identity, which is
      // what keeps an acknowledgement worth reading.
      final admin = lab.users.firstWhere(
        (u) => u.role == UserRole.administrator,
      );
      expect(lab.signInAs(admin), isFalse);
      expect(lab.currentUser.name, tech.name);
    });

    test('nobody is notified until an administrator picks them', () {
      final lab = LabState();

      // Adding somebody does not subscribe them.
      lab.addUser(
        name: 'Chan Wei',
        email: 'wei@university.edu',
        role: UserRole.technician,
        phone: '+60 11-111 1111',
      );
      final added = lab.users.last;
      expect(added.notifyByEmail, isFalse);
      expect(added.notifyByWhatsApp, isFalse);
      expect(lab.alertRecipients, isNot(contains(added)));

      lab.setUserChannels(added, email: true);
      expect(lab.alertRecipients, contains(added));
    });

    test('a technician cannot change who is notified', () {
      final lab = LabState();
      final lecturer = lab.users.firstWhere((u) => u.role == UserRole.viewer);
      final tech = lab.users.firstWhere((u) => u.role == UserRole.technician);
      lab.signInAs(tech);

      lab.setUserChannels(lecturer, email: true);

      expect(lecturer.notifyByEmail, isFalse);
    });

    test('an alert already waiting suppresses a duplicate', () {
      final lab = LabState();
      // The seeded smoke alert is unacknowledged, so a fresh reading of the
      // same condition must not stack another on top of it.
      final before = lab.activeAlertCount;

      lab.setSmokeDetected(true);

      expect(lab.activeAlertCount, before);
    });

    test('detecting smoke raises an alert as well as suspending control', () {
      final lab = LabState();
      // The seeded data opens with smoke present and its alert waiting; clear
      // both so the new event is what is being measured.
      lab.acknowledgeAllAlerts();
      lab.setSmokeDetected(false);
      final before = lab.activeAlertCount;

      lab.setSmokeDetected(true);

      // Without the alert the system knows the room is unsafe, stops acting
      // on it, and tells nobody.
      expect(lab.activeAlertCount, before + 1);
      expect(lab.alerts.first.level, StatusLevel.critical);
      expect(lab.alerts.first.category, AlertCategory.safety);
    });

    test('the smoke reading and the smoke alert start in agreement', () {
      final lab = LabState();

      // The seeded smoke alert is unresolved, so the room must read as smoky:
      // a "Normal" smoke tile beside a smoke alarm would contradict itself.
      final openSmoke = lab.alerts.any(
        (a) => a.category == AlertCategory.safety && !a.resolved,
      );
      expect(openSmoke, isTrue);
      expect(lab.smokeDetected, isTrue);
      expect(lab.activeRule, DecisionRule.smoke);
    });

    test('clearing the smoke resolves its alert', () {
      final lab = LabState();

      lab.setSmokeDetected(false);

      final safety = lab.alerts.where(
        (a) => a.category == AlertCategory.safety,
      );
      expect(safety.every((a) => a.resolved), isTrue);
      expect(lab.activeRule, isNot(DecisionRule.smoke));
    });

    test('a flickering smoke reading does not bury the list', () {
      final lab = LabState();
      lab.acknowledgeAllAlerts();
      final before = lab.activeAlertCount;

      lab.setSmokeDetected(true);
      lab.setSmokeDetected(false);
      lab.setSmokeDetected(true);

      // One event, one alert, however unsteady the reading.
      expect(lab.activeAlertCount, before + 1);
    });

    test('the comfort floor and lamp thresholds reach the engine', () {
      final lab = LabState();

      lab.saveThresholds(
        warning: 28,
        critical: 32,
        smoke: 60,
        vacancy: 10,
        preparation: 15,
        comfortLow: 19,
        darkBelow: 200,
        brightAbove: 700,
      );

      expect(lab.settings.comfortLowC, 19);
      expect(lab.settings.darkBelowLux, 200);
      expect(lab.settings.brightAboveLux, 700);
    });

    test('acknowledge all clears every active alert', () {
      final lab = LabState();
      expect(lab.activeAlertCount, greaterThan(0));

      final cleared = lab.acknowledgeAllAlerts();

      expect(cleared, greaterThan(0));
      expect(lab.activeAlertCount, 0);
    });

    test('putting one device on manual drops the master switch', () {
      final lab = LabState();
      expect(lab.automaticMaster, isTrue);

      lab.setEquipmentAutomatic(lab.equipment.first, false);

      expect(lab.automaticMaster, isFalse);
    });

    test('returning to automatic hands every device back', () {
      final lab = LabState();
      for (final item in lab.equipment) {
        item.isAutomatic = false;
      }

      lab.setAutomaticMaster(true);

      expect(lab.equipment.every((e) => e.isAutomatic), isTrue);
    });

    test('saved thresholds are kept', () {
      final lab = LabState();
      lab.saveThresholds(
        warning: 26,
        critical: 30,
        smoke: 75,
        vacancy: 5,
        preparation: 20,
      );

      expect(lab.warningTemperature, 26);
      expect(lab.smokeSensitivity, 75);

      lab.resetThresholds();
      expect(lab.warningTemperature, isNot(26));
    });
  });

  testWidgets('two screens under one LabScope see the same change', (
    tester,
  ) async {
    final lab = LabState();

    // Stands in for the Control tab and the Dashboard badge: two separate
    // widgets that both read the shared state.
    await tester.pumpWidget(
      LabScope(
        state: lab,
        child: MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                Builder(
                  builder: (context) => Text(
                    'lights on: ${LabScope.of(context).equipmentOnCount}',
                  ),
                ),
                Builder(
                  builder: (context) => Text(
                    'active alerts: ${LabScope.of(context).activeAlertCount}',
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    final onBefore = lab.equipmentOnCount;
    final alertsBefore = lab.activeAlertCount;
    expect(find.text('lights on: $onBefore'), findsOneWidget);
    expect(find.text('active alerts: $alertsBefore'), findsOneWidget);

    // Change made "on the Control tab".
    lab.setEquipmentOn(lab.equipment.firstWhere((e) => e.isOn), false);
    // Change made "on the Alerts tab".
    lab.acknowledgeAlert(
      lab.alerts.firstWhere((a) => !a.acknowledged && !a.resolved),
    );
    await tester.pump();

    // Both other widgets rebuilt without being told directly.
    expect(find.text('lights on: ${onBefore - 1}'), findsOneWidget);
    expect(find.text('active alerts: ${alertsBefore - 1}'), findsOneWidget);
  });

  group('EnvironmentScore', () {
    EnvironmentScore build({
      double temperature = 24,
      double humidity = 50,
      int lux = 420,
      bool smoke = false,
      bool occupied = true,
    }) {
      return EnvironmentScore.from(
        temperatureC: temperature,
        warningTemperature: 28,
        criticalTemperature: 32,
        humidityPercent: humidity,
        lightLux: lux,
        smokeDetected: smoke,
        occupied: occupied,
      );
    }

    test('a comfortable room scores full marks', () {
      final score = build();

      expect(score.value, 100);
      expect(score.label, 'Excellent');
      expect(score.problems, isEmpty);
    });

    test('every penalty names what caused it', () {
      final score = build(temperature: 30, humidity: 80, lux: 100);

      expect(score.value, lessThan(100));
      // The score is only trustworthy if its working is visible.
      expect(score.problems, isNotEmpty);
      for (final factor in score.problems) {
        expect(factor.note, isNotEmpty);
        expect(factor.penalty, greaterThan(0));
      }
    });

    test('temperature is scaled across the warning band', () {
      final justOver = build(temperature: 28.1);
      final nearCritical = build(temperature: 31.9);

      // 28.1 and 31.9 are both warnings, but not the same problem.
      expect(nearCritical.value, lessThan(justOver.value));
    });

    test('smoke caps the score whatever else is fine', () {
      final score = build(smoke: true);

      expect(score.value, lessThanOrEqualTo(10));
      expect(score.label, 'Unsafe');
      expect(score.level, StatusLevel.critical);
    });

    test('a dark empty room is the system working, not a fault', () {
      final empty = build(lux: 0, occupied: false);
      final occupied = build(lux: 0, occupied: true);

      expect(empty.value, 100);
      expect(occupied.value, lessThan(100));
    });
  });
}
