import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';

import '../models/lab_models.dart';

/// Which people receive alarm messages, at `labs/{lab}/private/notify`.
/// Only administrators and the board can read it.
///
/// The administrator ticks people; the app also writes their addresses as
/// plain lists (`emails`, `phones`), which is all the board reads.
class NotifyList {
  const NotifyList({this.email = const {}, this.whatsapp = const {}});

  /// The uids ticked for email and for WhatsApp.
  final Set<String> email;
  final Set<String> whatsapp;

  /// The most per channel, as the board keeps them.
  static const int maxEach = 10;

  /// Students never receive alarm messages.
  static bool canReceive(LabUser user) => user.role != UserRole.student;

  /// A plain email address, or null.
  static String? cleanEmail(String text) {
    final t = text.trim();
    return RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(t) ? t : null;
  }

  /// A Malaysian mobile number as digits with the country code
  /// ("60123456789"), however it was typed: +60 12-345 6789, 012-345 6789,
  /// 60123456789. Null for anything else, a foreign or a landline number
  /// included: WhatsApp needs a real Malaysian mobile.
  static String? cleanPhone(String text) {
    var digits = text.replaceAll(RegExp(r'[\s\-().+]'), '');
    if (!RegExp(r'^\d+$').hasMatch(digits)) return null;
    if (digits.startsWith('0')) digits = '6$digits';
    // 01X-XXX XXXX has 7 digits after the prefix, 011-XXXX XXXX has 8.
    return RegExp(r'^601[0-9]\d{7,8}$').hasMatch(digits) ? digits : null;
  }

  /// What is wrong with a typed phone number, or null when it is empty or
  /// a Malaysian mobile number.
  static String? phoneProblem(String text) =>
      text.trim().isEmpty || cleanPhone(text) != null ? null : phoneHint;

  static const phoneHint =
      'Use a Malaysian mobile number, e.g. 012-345 6789 or +60 12-345 6789.';
}

DocumentReference<Map<String, dynamic>> _doc(String labId) =>
    FirebaseFirestore.instance.doc('labs/$labId/private/notify');

/// Who is ticked, or nobody when nothing was saved; null without Firebase.
Future<NotifyList?> loadNotifyList({String labId = 'lab-b03'}) async {
  if (Firebase.apps.isEmpty) return null;
  final d = (await _doc(labId).get()).data();
  final people = d?['people'];
  if (people is! Map) return const NotifyList();
  final email = <String>{};
  final whatsapp = <String>{};
  people.forEach((uid, v) {
    if (uid is! String || v is! Map) return;
    if (v['email'] == true) email.add(uid);
    if (v['whatsapp'] == true) whatsapp.add(uid);
  });
  return NotifyList(email: email, whatsapp: whatsapp);
}

/// Saves who is ticked, and their addresses for the board. Null when it was
/// saved, else what went wrong.
Future<String?> saveNotifyList(
  NotifyList list,
  List<LabUser> users, {
  required String byName,
  String labId = 'lab-b03',
}) async {
  if (Firebase.apps.isEmpty) return 'Not connected to the database.';
  final people = <String, Map<String, bool>>{};
  final emails = <String>[];
  final phones = <String>[];
  for (final u in users) {
    if (!NotifyList.canReceive(u)) continue;
    final mail = NotifyList.cleanEmail(u.email);
    final phone = NotifyList.cleanPhone(u.phone);
    final byEmail = list.email.contains(u.id) && mail != null;
    final byWhatsApp = list.whatsapp.contains(u.id) && phone != null;
    if (!byEmail && !byWhatsApp) continue;
    people[u.id] = {'email': byEmail, 'whatsapp': byWhatsApp};
    if (byEmail && !emails.contains(mail)) emails.add(mail);
    if (byWhatsApp && !phones.contains(phone)) phones.add(phone);
  }
  if (emails.length > NotifyList.maxEach ||
      phones.length > NotifyList.maxEach) {
    return 'At most ${NotifyList.maxEach} people for each.';
  }
  try {
    await _doc(labId)
        .set({
          'emailOn': emails.isNotEmpty,
          'whatsappOn': phones.isNotEmpty,
          'emails': emails,
          'phones': phones,
          'people': people,
          'updatedBy': byName,
          'updatedAt': FieldValue.serverTimestamp(),
        })
        .timeout(const Duration(seconds: 15));
    return null;
  } on TimeoutException {
    return 'No answer from the internet. Check before trying again.';
  } on FirebaseException catch (e) {
    return e.code == 'permission-denied'
        ? 'Only an administrator can change this.'
        : 'Could not save (${e.code}).';
  }
}
