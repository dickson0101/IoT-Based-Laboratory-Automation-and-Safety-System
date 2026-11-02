import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lab_monitoring_system/data/app_auth.dart';

/// Accepts any password, so widget tests run without Firebase or a network.
///
/// Never reports a sign-in on [signedInChanges], which keeps the live
/// Firestore feed switched off during tests.
class FakeAuth implements AppAuth {
  @override
  Stream<bool> get signedInChanges => const Stream.empty();

  @override
  Future<void> signIn(String email, String password) async {}

  @override
  Future<void> signOut() async {}
}

/// The sign-in form starts empty, so tests type a valid-looking account.
Future<void> fillSignInForm(WidgetTester tester) async {
  await tester.enterText(
    find.byType(TextFormField).at(0),
    'admin@university.edu',
  );
  await tester.enterText(find.byType(TextFormField).at(1), 'test-password');
}
