import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

  /// True when somebody signed in earlier with "Keep me signed in" ticked and
  /// has not signed out since, so the sign-in page can be skipped.
  Future<bool> hasSavedSession();

  /// Throws [SignInFailure] when the credentials are refused. [remember] is
  /// the "Keep me signed in" box.
  Future<void> signIn(String email, String password, {bool remember = true});

  Future<void> signOut();

  /// The signed-in account's id and email; null when nobody is signed in.
  ({String id, String email})? get account;

  /// Creates a sign-in account for somebody else and returns its id,
  /// without signing the current person out. Throws [SignInFailure].
  Future<String> createAccount(String email, String password);

  /// The signed-in person's new password, after checking the current one.
  /// Throws [SignInFailure].
  Future<void> changePassword(String current, String next);

  /// Emails [email] a link to set a new password. Throws [SignInFailure].
  Future<void> sendPasswordReset(String email);

  /// Sends a link to [newEmail]; once it is opened, that is the sign-in
  /// email. The current password is checked first. Throws [SignInFailure].
  Future<void> changeEmail(String password, String newEmail);
}

class FirebaseAppAuth implements AppAuth {
  final FirebaseAuth _auth = FirebaseAuth.instance;

  static const _rememberKey = 'keep_signed_in';

  @override
  Stream<bool> get signedInChanges =>
      _auth.authStateChanges().map((user) => user != null);

  @override
  Future<bool> hasSavedSession() async {
    // Firebase restores the last session by itself; the first event says
    // whether there was one. Give up after a few seconds without a network.
    final user = await _auth.authStateChanges().first.timeout(
      const Duration(seconds: 4),
      onTimeout: () => null,
    );
    if (user == null) return false;
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_rememberKey) ?? true) return true;
    // Signed in last time without "Keep me signed in": ask again.
    await _auth.signOut();
    return false;
  }

  @override
  Future<void> signIn(
    String email,
    String password, {
    bool remember = true,
  }) async {
    // Credentials are checked by Firebase Authentication; the app stores none.
    try {
      await _auth.signInWithEmailAndPassword(email: email, password: password);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_rememberKey, remember);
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

  @override
  ({String id, String email})? get account {
    final user = _auth.currentUser;
    return user == null ? null : (id: user.uid, email: user.email ?? '');
  }

  /// Firebase asks for the current password again before an account change.
  Future<User> _confirmPassword(String password) async {
    final user = _auth.currentUser;
    final email = user?.email;
    if (user == null || email == null) {
      throw const SignInFailure('Sign in again first.');
    }
    await user.reauthenticateWithCredential(
      EmailAuthProvider.credential(email: email, password: password),
    );
    return user;
  }

  @override
  Future<void> changePassword(String current, String next) async {
    try {
      final user = await _confirmPassword(current);
      await user.updatePassword(next);
    } on FirebaseAuthException catch (e) {
      throw SignInFailure(switch (e.code) {
        'invalid-credential' ||
        'wrong-password' => 'The current password is not right.',
        'weak-password' => 'Use a password of at least 6 characters.',
        'network-request-failed' => 'No internet connection.',
        'too-many-requests' => 'Too many attempts. Try again later.',
        _ => 'The password was not changed (${e.code}).',
      });
    }
  }

  @override
  Future<void> changeEmail(String password, String newEmail) async {
    try {
      final user = await _confirmPassword(password);
      await user.verifyBeforeUpdateEmail(newEmail);
    } on FirebaseAuthException catch (e) {
      throw SignInFailure(switch (e.code) {
        'invalid-credential' ||
        'wrong-password' => 'The password is not right.',
        'invalid-email' => 'That does not look like an email address.',
        'email-already-in-use' => 'Another account already uses that email.',
        'network-request-failed' => 'No internet connection.',
        'too-many-requests' => 'Too many attempts. Try again later.',
        _ => 'The email was not changed (${e.code}).',
      });
    }
  }

  @override
  Future<void> sendPasswordReset(String email) async {
    try {
      await _auth.sendPasswordResetEmail(email: email);
    } on FirebaseAuthException catch (e) {
      throw SignInFailure(switch (e.code) {
        'invalid-email' => 'That does not look like an email address.',
        'network-request-failed' => 'No internet connection.',
        'too-many-requests' => 'Too many attempts. Try again later.',
        // Never says whether an account exists.
        _ => 'The email could not be sent (${e.code}).',
      });
    }
  }

  @override
  Future<String> createAccount(String email, String password) async {
    // A second, separate Firebase app: creating an account signs into it,
    // and doing that on the main app would sign the administrator out.
    final app =
        Firebase.apps.where((a) => a.name == 'account-maker').firstOrNull ??
        await Firebase.initializeApp(
          name: 'account-maker',
          options: Firebase.app().options,
        );
    final maker = FirebaseAuth.instanceFor(app: app);
    try {
      final created = await maker.createUserWithEmailAndPassword(
        email: email,
        password: password,
      );
      return created.user!.uid;
    } on FirebaseAuthException catch (e) {
      throw SignInFailure(switch (e.code) {
        'email-already-in-use' =>
          'That email already has a sign-in. Delete it in the Firebase '
              'console, or use another email.',
        'invalid-email' => 'That does not look like an email address.',
        'weak-password' => 'Use a password of at least 6 characters.',
        'network-request-failed' => 'No internet connection.',
        _ => 'Could not create the account (${e.code}).',
      });
    } finally {
      await maker.signOut();
    }
  }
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
