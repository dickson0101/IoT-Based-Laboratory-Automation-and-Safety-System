// Local layout preview: the app on example data, with no Firebase.
//
//   flutter build web -t tool/preview_main.dart
//
// ?state=offline|suspected|danger|clear and ?role=technician|viewer|student
// choose what it shows. Nothing here is part of the real app.
import 'package:flutter/material.dart';
import 'package:lab_monitoring_system/data/app_auth.dart';
import 'package:lab_monitoring_system/main.dart';
import 'package:lab_monitoring_system/models/lab_models.dart';
import 'package:lab_monitoring_system/models/lab_status.dart';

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
}

void main() {
  final query = Uri.base.queryParameters;
  final role = UserRole.parse(query['role']) ?? UserRole.administrator;
  final status = switch (query['state']) {
    'offline' => exampleStatus(
      at: exampleNow.subtract(const Duration(days: 3)),
    ),
    'suspected' => exampleStatus(level: SafetyLevel.suspected),
    'danger' => exampleStatus(level: SafetyLevel.confirmed, eventId: 'evt-2'),
    'clear' => exampleStatus(
      level: SafetyLevel.clear,
      canCheck: true,
      eventId: 'evt-2',
    ),
    _ => exampleStatus(),
  };
  final lab = exampleLab(role: role, status: status)
    ..applyAlerts([exampleAlert(acknowledged: query['state'] == 'clear')]);
  runApp(SmartLabApp(auth: _PreviewAuth(), state: lab));
}
