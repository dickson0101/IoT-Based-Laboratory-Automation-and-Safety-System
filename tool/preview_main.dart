// Local layout preview: the app on example data, with no Firebase.
//
//   flutter build web -t tool/preview_main.dart
//
// ?state=offline|suspected|medium|danger|clear|paused and ?role=technician|viewer|student
// choose what it shows. Nothing here is part of the real app.
import 'package:flutter/material.dart';
import 'package:lab_monitoring_system/data/app_auth.dart';
import 'package:lab_monitoring_system/logic/alarm_advice.dart';
import 'package:lab_monitoring_system/main.dart';
import 'package:lab_monitoring_system/models/device_reading.dart';
import 'package:lab_monitoring_system/models/lab_models.dart';
import 'package:lab_monitoring_system/models/lab_status.dart';
import 'package:lab_monitoring_system/logic/lab_time.dart';
import 'package:lab_monitoring_system/screens/automation_settings_screen.dart';
import 'package:lab_monitoring_system/screens/report_screen.dart';

import '../test/support/example_lab.dart';

class _PreviewAuth implements AppAuth {
  @override
  Stream<bool> get signedInChanges => const Stream.empty();

  @override
  Future<bool> hasSavedSession() async => true;

  @override
  Future<void> signIn(
    String email,
    String password, {
    bool remember = true,
  }) async {}

  @override
  Future<void> signOut() async {}

  @override
  ({String id, String email})? get account => null;

  @override
  Future<String> createAccount(String email, String password) async =>
      'account-$email';

  @override
  Future<void> changePassword(String current, String next) async {}

  @override
  Future<void> sendPasswordReset(String email) async {}

  @override
  Future<void> changeEmail(String password, String newEmail) async {}
}

void main() {
  final query = Uri.base.queryParameters;
  final role = UserRole.parse(query['role']) ?? UserRole.administrator;
  final status = switch (query['state']) {
    'offline' => exampleStatus(
      at: exampleNow.subtract(const Duration(days: 3)),
    ),
    'suspected' => exampleStatus(level: SafetyLevel.suspected),
    'danger' => exampleStatus(
      level: SafetyLevel.confirmed,
      canCheck: true,
      eventId: 'evt-2',
    ),
    'medium' => exampleStatus(
      level: SafetyLevel.confirmed,
      gas: GasLevel.medium,
      canCheck: true,
      canRaise: true,
      eventId: 'evt-2',
    ),
    'clear' => exampleStatus(
      level: SafetyLevel.clear,
      canCheck: true,
      eventId: 'evt-2',
    ),
    'paused' => exampleStatus(
      level: SafetyLevel.paused,
      pausedBy: 'Example Technician',
    ),
    _ => exampleStatus(),
  };
  // The report on example numbers: weekdays busier, afternoons warmer.
  final today = LabTime.day(LabTime.wall(exampleNow));
  ReportScreen.loadDays = (from, until) async =>
      exampleDayStats(from, until, today);
  ReportScreen.loadMinutes = ({required since, until}) async {
    final day = LabTime.day(LabTime.wall(since));
    final minutes = exampleReadings(
      day,
      untilMinute: day == today
          ? LabTime.minuteOf(LabTime.wall(exampleNow))
          : 1440,
    );
    // As the board packs them: every second, with a short heat test.
    for (final (i, r) in minutes.indexed) {
      final end = r.recordedAt.millisecondsSinceEpoch ~/ 1000 + 59;
      double hot(int s) => switch (i * 60 + s - 501 * 60) {
        final t when t < 20 || t > 150 => 0,
        final t when t < 50 => (t - 20) / 30 * 8,
        final t => 8 * (1 - (t - 50) / 100),
      };
      final temps = [
        for (var s = 0; s < 60; s++)
          ((r.temperatureC ?? 0) + hot(s ~/ 2 * 2)).toStringAsFixed(1),
      ];
      minutes[i] = DeviceReading(
        temperatureC: r.temperatureC,
        temperatureMaxC: temps
            .map(double.parse)
            .reduce((a, b) => a > b ? a : b),
        humidityPercent: r.humidityPercent,
        lightLux: null,
        pirMotion: false,
        radarPresent: r.radarPresent,
        smokeMilliVolts: r.smokeMilliVolts,
        recordedAt: DateTime.fromMillisecondsSinceEpoch(end * 1000),
        outputs: r.outputs,
        secondsFrom: end - 59,
        temperatureSeconds: temps.join(','),
        humiditySeconds: List.filled(
          60,
          r.humidityPercent!.toStringAsFixed(0),
        ).join(','),
        smokeSeconds: [
          for (var s = 0; s < 60; s++) r.smokeMilliVolts + (s * 7) % 11,
        ].join(','),
        presentSeconds: [
          for (var s = 0; s < 60; s++) r.radarPresent && s % 23 > 3 ? 1 : 0,
        ].join(),
      );
    }
    return minutes;
  };
  final lab = exampleLab(role: role, status: status)
    ..applyAlerts([exampleAlert(acknowledged: query['state'] == 'clear')]);
  // A timetable with course codes, as a real one has.
  if (query['codes'] != null) {
    ScheduleEntry course(String code, String subject, String from, String to) =>
        ScheduleEntry(
          id: '$code$from',
          code: code,
          subject: subject,
          startTime: from,
          endTime: to,
          lecturer: 'Example Lecturer',
          room: 'B-03',
        );
    lab.applySchedule({
      0: [
        course('AMPU3263', 'Leadership', '8:00 AM', '11:00 AM'),
        course('BTIS3204', 'Networks', '2:00 PM', '3:00 PM'),
      ],
      1: [
        course(
          'CMPU3323',
          'Computer Networks Laboratory',
          '8:00 AM',
          '11:00 AM',
        ),
        course('BTSE2043', 'Human Computer Interaction', '2:00 PM', '2:30 PM'),
      ],
      2: [
        course(
          'BTSE2153',
          'Software Evolution and Maintenance',
          '8:00 AM',
          '12:00 PM',
        ),
      ],
    });
  }
  if (query['ai'] != null) {
    AutomationSettingsScreen.showAdvice(
      const AlarmAdvice(
        riseMv: 200,
        levelMv: 1300,
        heatC: 45,
        why: [
          'Normal here is about 606 mV.',
          'Ordinary readings stay under 720 mV, so Low starts at 800 mV.',
          'The room reached 31 °C at most; 45 °C means something is wrong.',
        ],
        byAi: true,
      ),
    );
  }
  runApp(LaboratoryApp(auth: _PreviewAuth(), state: lab));
}
