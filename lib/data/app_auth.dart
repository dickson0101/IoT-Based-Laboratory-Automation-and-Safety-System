import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/widgets.dart';

/// Thrown when sign-in is refused, with a message fit to show the user.
class SignInFailure implements Exception {
  const SignInFailure(this.message);
  final String message;
}

/// Who checks the password. The real app uses Firebase Authentication; the
/// widget tests pass a stand-in so they run without a network.
abstract class AppAuth {
  /// True when somebody signs in, false when they sign out.
  Stream<bool> get signedInChanges;

  /// Throws [SignInFailure] when the credentials are refused.
  Future<void> signIn(String email, String password);

  Future<void> signOut();
}

class FirebaseAppAuth implements AppAuth {
  final FirebaseAuth _auth = FirebaseAuth.instance;

  @override
  Stream<bool> get signedInChanges =>
      _auth.authStateChanges().map((user) => user != null);

  @override
  Future<void> signIn(String email, String password) async {
    // Credentials are checked by Firebase Authentication; the app stores none.
    try {
      await _auth.signInWithEmailAndPassword(email: email, password: password);
    } on FirebaseAuthException catch (e) {
      throw SignInFailure(switch (e.code) {
        'invalid-credential' ||
        'wrong-password' ||
        'user-not-found' => 'Email or password is incorrect.',
        'network-request-failed' => 'No internet connection.',
        'too-many-requests' => 'Too many attempts. Try again later.',
        _ => 'Sign-in failed (${e.code}).',
      });
    }
  }

  @override
  Future<void> signOut() => _auth.signOut();
}

/// Makes the [AppAuth] reachable from the sign-in and sign-out screens.
class AuthScope extends InheritedWidget {
  const AuthScope({super.key, required this.auth, required super.child});

  final AppAuth auth;

  static AppAuth of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AuthScope>()!.auth;

  @override
  bool updateShouldNotify(AuthScope oldWidget) => auth != oldWidget.auth;
}
