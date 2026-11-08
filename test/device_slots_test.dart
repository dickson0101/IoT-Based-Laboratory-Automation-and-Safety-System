import 'package:flutter_test/flutter_test.dart';
import 'package:lab_monitoring_system/models/lab_models.dart';
import 'package:lab_monitoring_system/state/lab_state.dart';

void main() {
  group('Adding devices', () {
    test('only output 5 is free with the four built-in devices', () {
      final lab = LabState();

      expect(lab.freeSlots, [5]);
    });

    test('a new light takes the free output and follows the rules', () {
      final lab = LabState();

      final lamp = lab.addEquipment(
        name: 'Bench lamp',
        kind: DeviceKind.light,
        zone: 'Bench 2',
        slot: 5,
      );

      expect(lab.equipment, contains(lamp));
      expect(lamp.isLight, isTrue);
      expect(lamp.isAutomatic, isTrue);
      expect(lab.freeSlots, isEmpty);
    });

    test('removing a device frees its output again', () {
      final lab = LabState();
      final rear = lab.equipment.firstWhere((e) => e.slot == 3);

      lab.removeEquipment(rear);

      expect(lab.equipment, isNot(contains(rear)));
      expect(lab.freeSlots, [3, 5]);
    });

    test('syncing from the cloud keeps the on/off state of known devices', () {
      final lab = LabState();
      final main = lab.equipment.firstWhere((e) => e.slot == 1);
      lab.setAutomaticMaster(false);
      lab.setEquipmentAutomatic(main, false);
      lab.setEquipmentOn(main, true);

      lab.syncEquipment([
        EquipmentItem(
          id: main.id,
          name: main.name,
          icon: main.icon,
          zone: main.zone,
          isOn: false,
          isAutomatic: true,
          kind: DeviceKind.light,
          slot: 1,
        ),
      ]);

      expect(lab.equipment, hasLength(1));
      expect(lab.equipment.single.isOn, isTrue);
      expect(lab.equipment.single.isAutomatic, isFalse);
    });
  });
}
