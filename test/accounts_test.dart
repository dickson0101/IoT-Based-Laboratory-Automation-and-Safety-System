import 'package:flutter_test/flutter_test.dart';
import 'package:lab_monitoring_system/models/lab_models.dart';
import 'package:lab_monitoring_system/state/lab_state.dart';

LabUser person(String id, UserRole role) => LabUser(
  id: id,
  name: 'Person $id',
  email: '$id@university.edu',
  role: role,
);

void main() {
  group('Real accounts', () {
    test('before a profile loads, nobody can control anything', () {
      final lab = LabState(demoData: false)..syncUsers([], myId: 'nobody');

      expect(lab.currentUser.role, UserRole.viewer);
      expect(lab.canControl, isFalse);
      expect(lab.canManagePeople, isFalse);
    });

    test('the signed-in account decides what the app allows', () {
      final lab = LabState();

      lab.setAccount(person('uid-1', UserRole.viewer));

      expect(lab.currentUser.id, 'uid-1');
      expect(lab.canControl, isFalse);
      expect(lab.canAcknowledge, isFalse);
      expect(lab.liveAccounts, isTrue);
    });

    test('an administrator sees everyone, marked by who is signed in', () {
      final lab = LabState();

      lab.syncUsers([
        person('uid-admin', UserRole.administrator),
        person('uid-tech', UserRole.technician),
      ], myId: 'uid-admin');

      expect(lab.users, hasLength(2));
      expect(lab.currentUser.id, 'uid-admin');
      expect(lab.canManagePeople, isTrue);
      expect(lab.users.where((u) => u.isSignedIn), hasLength(1));
    });

    test('the read-only role is called Lecturer, as in the report', () {
      expect(UserRole.viewer.label, 'Lecturer');
    });
  });
}
