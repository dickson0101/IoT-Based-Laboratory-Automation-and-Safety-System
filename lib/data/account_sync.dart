import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../models/lab_models.dart';
import '../state/lab_state.dart';

/// Links the signed-in Firebase account to a person in the app.
///
/// Each account has a profile at `users/{uid}` holding its name and role.
/// Signing in loads that profile, so the app shows who really signed in and
/// allows only what their role allows. An account with no profile yet gets
/// one with the least access (Lecturer); an administrator raises it.
///
/// Administrators also see everybody's profile, and the changes they make on
/// the People page (role, name, phone, alerts, adding or removing a person)
/// are written back here.
class AccountSync {
  AccountSync(this._state, {required this.uid, required this.email});

  final LabState _state;
  final String uid;
  final String email;

  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _own;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _everyone;

  /// What Firestore holds for each person, to tell what changed here; null
  /// until the full list has loaded (administrators only).
  Map<String, String>? _stored;

  CollectionReference<Map<String, dynamic>> get _users =>
      FirebaseFirestore.instance.collection('users');

  Future<void> start() async {
    try {
      final mine = await _users.doc(uid).get();
      if (!mine.exists) {
        await _users.doc(uid).set({
          'name': _nameFromEmail(email),
          'email': email,
          'role': UserRole.viewer.name,
          'phone': '',
          'notifyByEmail': false,
          'notifyByWhatsApp': false,
          'createdAt': FieldValue.serverTimestamp(),
        });
      }
    } catch (error) {
      debugPrint('Could not set up the account profile: $error');
    }
    _own = _users.doc(uid).snapshots().listen(_onOwn, onError: _onError);
    _state.addListener(_pushChanges);
  }

  void stop() {
    _own?.cancel();
    _own = null;
    _everyone?.cancel();
    _everyone = null;
    _stored = null;
    _state.removeListener(_pushChanges);
  }

  void _onOwn(DocumentSnapshot<Map<String, dynamic>> snapshot) {
    final data = snapshot.data();
    if (data == null) return;
    final me = _fromDoc(snapshot.id, data);
    final isAdmin = me.role == UserRole.administrator;

    if (isAdmin && _everyone == null) {
      _everyone = _users.snapshots().listen(_onEveryone, onError: _onError);
    } else if (!isAdmin) {
      _everyone?.cancel();
      _everyone = null;
      _stored = null;
      _state.syncUsers([me], myId: uid);
      return;
    }
    if (_stored == null) _state.setAccount(me);
  }

  void _onEveryone(QuerySnapshot<Map<String, dynamic>> snapshot) {
    final people = [
      for (final doc in snapshot.docs)
        // The board's own sign-in is an account too, but not a person.
        if (doc.data()['role'] != 'device') _fromDoc(doc.id, doc.data()),
    ];
    _stored = {for (final p in people) p.id: _signature(p)};
    _state.syncUsers(people, myId: uid);
  }

  /// Writes what an administrator changed on the People page.
  void _pushChanges() {
    final stored = _stored;
    if (stored == null || !_state.canManagePeople) return;
    final current = {for (final u in _state.users) u.id: u};

    for (final person in current.values) {
      final signature = _signature(person);
      final previous = stored[person.id];
      if (previous == signature) continue;
      stored[person.id] = signature;
      _users
          .doc(person.id)
          .set(_toDoc(person), SetOptions(merge: true))
          .catchError(_writeFailed);
    }
    for (final id in stored.keys.toList()) {
      if (current.containsKey(id)) continue;
      stored.remove(id);
      // Removing the profile takes away all access; the sign-in account
      // itself can only be deleted from the Firebase console.
      _users.doc(id).delete().catchError(_writeFailed);
    }
  }

  static String _signature(LabUser u) =>
      '${u.name}|${u.email}|${u.role.name}|${u.phone}|'
      '${u.notifyByEmail}|${u.notifyByWhatsApp}';

  static Map<String, dynamic> _toDoc(LabUser u) => {
    'name': u.name,
    'email': u.email,
    'role': u.role.name,
    'phone': u.phone,
    'notifyByEmail': u.notifyByEmail,
    'notifyByWhatsApp': u.notifyByWhatsApp,
  };

  static LabUser _fromDoc(String id, Map<String, dynamic> d) => LabUser(
    id: id,
    name: d['name'] as String? ?? 'Unnamed',
    email: d['email'] as String? ?? '',
    role: UserRole.values.firstWhere(
      (r) => r.name == d['role'],
      orElse: () => UserRole.viewer,
    ),
    phone: d['phone'] as String? ?? '',
    notifyByEmail: d['notifyByEmail'] == true,
    notifyByWhatsApp: d['notifyByWhatsApp'] == true,
  );

  /// "dickson.lee050101@gmail.com" -> "Dickson Lee050101", a starting name
  /// the person or an administrator can change.
  static String _nameFromEmail(String email) {
    final local = email.split('@').first;
    final words = local
        .split(RegExp(r'[._\-]+'))
        .where((w) => w.isNotEmpty)
        .map((w) => w[0].toUpperCase() + w.substring(1));
    return words.isEmpty ? 'New user' : words.join(' ');
  }

  void _onError(Object error) {
    debugPrint('Account sync stopped: $error');
  }

  void _writeFailed(Object error) {
    debugPrint('Could not save a profile: $error');
  }
}
