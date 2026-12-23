import 'package:flutter_test/flutter_test.dart';
import 'package:lab_monitoring_system/data/phone_alerts.dart';

void main() {
  group('Booking notification text', () {
    test('who, when and why', () {
      final (title, body) = bookingNotice({
        'byName': 'Sam Student',
        'date': '2026-12-03',
        'start': 14 * 60,
        'end': 16 * 60,
        'purpose': ' Project work ',
      }, request: false);
      expect(title, 'New booking');
      expect(body, 'Sam Student · Thu 3 Dec, 14:00 to 16:00 · Project work');
    });

    test('a request says it waits; missing fields are left out', () {
      final (title, body) = bookingNotice({'date': 'x'}, request: true);
      expect(title, 'Booking request waiting for you');
      expect(body, 'Someone');
    });
  });

  // Supervisor's review, 2026-12-19: Low tells nobody, Medium the
  // technicians, High everybody.
  group('Who hears about an alarm', () {
    Map<String, dynamic> alarm(String? level, {String stage = 'confirmed'}) => {
      'category': 'safety',
      'stage': stage,
      'level': ?level,
    };

    test('Low tells nobody', () {
      for (final role in ['technician', 'administrator', 'viewer']) {
        expect(
          alarmToTell(alarm('low', stage: 'suspected'), role: role),
          isNull,
        );
      }
    });

    test('Medium tells technicians only', () {
      expect(alarmToTell(alarm('medium'), role: 'technician'), 'medium');
      expect(alarmToTell(alarm('medium'), role: 'administrator'), isNull);
      expect(alarmToTell(alarm('medium'), role: 'viewer'), isNull);
      expect(alarmToTell(alarm('medium'), role: 'student'), isNull);
    });

    test('High tells everybody, heat too', () {
      for (final role in ['technician', 'administrator', 'viewer', 'student']) {
        expect(alarmToTell(alarm('high'), role: role), 'high');
      }
      expect(
        alarmToTell({
          'category': 'temperature',
          'stage': 'confirmed',
          'level': 'high',
        }, role: 'viewer'),
        'high',
      );
    });

    test('closed alarms and sensor faults tell nobody', () {
      expect(
        alarmToTell(alarm('high', stage: 'checked'), role: 'viewer'),
        isNull,
      );
      expect(
        alarmToTell({
          'category': 'connectivity',
          'stage': 'fault',
        }, role: 'technician'),
        isNull,
      );
    });

    test('an alarm from an older board counts as High', () {
      expect(alarmToTell(alarm(null), role: 'viewer'), 'high');
    });

    test('the title says the level', () {
      expect(
        alarmNotice({'title': 'Smoke detected', 'level': 'medium'}).$1,
        'Medium: Smoke detected',
      );
    });
  });
}
