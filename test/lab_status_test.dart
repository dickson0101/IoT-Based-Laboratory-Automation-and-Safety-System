import 'package:flutter_test/flutter_test.dart';
import 'package:lab_monitoring_system/models/lab_models.dart';
import 'package:lab_monitoring_system/models/lab_status.dart';

DateTime? toDate(Object? value) => value is DateTime ? value : null;

final at = DateTime.utc(2026, 11, 23, 1, 30);

/// The document exactly as the board's cloud test says it is written.
Map<String, dynamic> document([Map<String, dynamic> change = const {}]) => {
  'schema': 2,
  'temperatureC': 46.0,
  'humidityPercent': null,
  'lightLux': 200.0,
  'smokeMilliVolts': 2300,
  'pirMotion': false,
  'radarPresent': true,
  'occupied': true,
  'safety': {
    'state': 'confirmed',
    'warmingUp': false,
    'fault': false,
    'canCheck': false,
    'eventId': 'evt-1795395600-00abcd',
    'causes': ['smoke', 'heat'],
  },
  'slots': {
    '1': {'on': true, 'mode': 'auto', 'reason': 'safety', 'kind': 'light'},
    '4': {'on': false, 'mode': 'manual', 'reason': 'safety', 'kind': 'cooling'},
  },
  'demo': {'active': true, 'until': at, 'minute': 465},
  'lastCommands': {
    'slot4': {'id': 'request-7', 'accepted': false},
  },
  'cameraUrl': 'http://192.168.0.9/capture',
  'wifiRssi': -50,
  'occurredAt': at,
  'updatedAt': at,
  ...change,
};

LabStatus parse(Map<String, dynamic> data) =>
    LabStatus.fromMap(data, toDate: toDate);

void main() {
  test('reads everything the board writes', () {
    final status = parse(document());

    expect(status.updatedAt, at);
    expect(status.safety!.level, SafetyLevel.confirmed);
    expect(status.safety!.smoke && status.safety!.heat, isTrue);
    expect(status.safety!.eventId, 'evt-1795395600-00abcd');
    expect(status.humidityPercent, isNull);
    expect(status.slots[1]!.on, isTrue);
    expect(status.slots[1]!.reason, SlotReason.safety);
    expect(status.slots[4]!.manual, isTrue);
    expect(status.demo.minute, 465);
    expect(status.lastCommands['slot4']!.accepted, isFalse);
  });

  test('cooling off for want of a class reads as such', () {
    final status = parse(
      document({
        'slots': {
          '4': {
            'on': false,
            'mode': 'auto',
            'reason': 'noClass',
            'kind': 'cooling',
          },
        },
      }),
    );
    expect(status.slots[4]!.reason, SlotReason.noClass);
    expect(status.slots[4]!.reason.plain, 'no class or booking');
  });

  test('a clear alarm is still an alarm', () {
    final status = parse(
      document({
        'safety': {'state': 'clear', 'canCheck': true},
      }),
    );
    expect(status.safety!.isAlarm, isTrue);
    expect(status.safety!.canCheck, isTrue);
  });

  test('an unknown safety state is never read as normal', () {
    for (final bad in <Object?>[
      null,
      'normal',
      {'state': 'fine'},
      {'state': 7},
    ]) {
      expect(parse(document({'safety': bad})).safety, isNull, reason: '$bad');
    }
  });

  test('the old program is readings only', () {
    final status = parse({
      'temperatureC': 29.1,
      'smokeMilliVolts': 560,
      'recordedAt': at,
    });
    expect(status.safety, isNull);
    expect(status.temperatureC, 29.1);
    expect(status.slots, isEmpty);
  });

  test('wrong types do not throw', () {
    final status = parse(
      document({
        'temperatureC': 'hot',
        'occupied': 'yes',
        'slots': {'1': 'on', 'x': null},
        'lastCommands': {'slot1': 4},
        'demo': 'on',
        'updatedAt': 'today',
      }),
    );
    expect(status.temperatureC, isNull);
    expect(status.occupied, isNull);
    expect(status.slots, isEmpty);
    expect(status.lastCommands, isEmpty);
    expect(status.demo.active, isFalse);
    expect(status.updatedAt, isNull);
  });

  test('an unknown role is an error, never a quiet lecturer', () {
    expect(UserRole.parse('student'), UserRole.student);
    // "viewer" is how a lecturer is stored.
    expect(UserRole.parse('viewer')!.label, 'Lecturer');
    // Technicians are their own role again (2026-12-05): they repair.
    expect(UserRole.parse('technician'), UserRole.technician);
    for (final bad in <Object?>['Administrator', 'admin', '', null, 'device']) {
      expect(UserRole.parse(bad), isNull, reason: '$bad');
    }
  });
}
