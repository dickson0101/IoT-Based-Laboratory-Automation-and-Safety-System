// Temporary local preview: runs the app with a stand-in sign-in and no
// Firebase, so the layout can be checked without a real account.
import 'package:flutter/material.dart';
import 'package:lab_monitoring_system/data/app_auth.dart';
import 'package:lab_monitoring_system/main.dart';

class _PreviewAuth implements AppAuth {
  @override
  Stream<bool> get signedInChanges => const Stream.empty();
  @override
  Future<bool> hasSavedSession() async => false;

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

void main() => runApp(SmartLabApp(auth: _PreviewAuth()));
