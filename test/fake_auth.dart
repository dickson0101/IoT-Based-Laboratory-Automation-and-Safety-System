import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lab_monitoring_system/data/app_auth.dart';

/// Accepts any password, so widget tests run without Firebase or a network.
///
/// Never reports a sign-in on [signedInChanges], which keeps the live
/// Firestore feed switched off during tests.
class FakeAuth implements AppAuth {
  FakeAuth({this.savedSession = false});

  /// Pretends somebody stayed signed in from an earlier visit.
  final bool savedSession;

  @override
  Stream<bool> get signedInChanges => const Stream.empty();

  @override
  Future<bool> hasSavedSession() async => savedSession;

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

  /// What the profile and sign-in screens asked for.
  final List<String> asked = [];

  @override
  Future<void> changePassword(String current, String next) async {
    if (current != 'old-password') {
      throw const SignInFailure('The current password is not right.');
    }
    asked.add('password');
  }

  @override
  Future<void> changeEmail(String password, String newEmail) async =>
      asked.add('email $newEmail');

  @override
  Future<void> sendPasswordReset(String email) async =>
      asked.add('reset $email');
}

/// The sign-in form starts empty, so tests type a valid-looking account.
Future<void> fillSignInForm(WidgetTester tester) async {
  await tester.enterText(
    find.byType(TextFormField).at(0),
    'admin@university.edu',
  );
  await tester.enterText(find.byType(TextFormField).at(1), 'test-password');
}
