import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';

/// One day's note (A3), stored at `labs/{lab}/insights/{yyyy-mm-dd}`.
class DailyInsight {
  const DailyInsight(this.text);

  final String text;
}

CollectionReference<Map<String, dynamic>> _insights(String labId) =>
    FirebaseFirestore.instance.collection('labs/$labId/insights');

/// The note for [day], or null when there is none yet or no Firebase
/// (tests and the local preview).
Future<DailyInsight?> loadInsight(
  String day, {
  String labId = 'lab-b03',
}) async {
  if (Firebase.apps.isEmpty) return null;
  final snapshot = await _insights(labId).doc(day).get();
  final text = snapshot.data()?['text'];
  return text is String && text.isNotEmpty ? DailyInsight(text) : null;
}

/// Saves [text] as the note for [day] unless someone else's is already
/// there, and returns whichever is kept: one note a day, written once.
Future<DailyInsight> saveInsightOnce(
  String day,
  String text, {
  required String byId,
  required String model,
  String labId = 'lab-b03',
}) async {
  final doc = _insights(labId).doc(day);
  try {
    return await FirebaseFirestore.instance.runTransaction((tx) async {
      final existing = await tx.get(doc);
      final kept = existing.data()?['text'];
      if (kept is String && kept.isNotEmpty) return DailyInsight(kept);
      tx.set(doc, {
        'text': text,
        'createdAt': FieldValue.serverTimestamp(),
        'byId': byId,
        'model': model,
      });
      return DailyInsight(text);
    });
  } on FirebaseException {
    // Most likely someone else wrote it a moment earlier.
    return await loadInsight(day, labId: labId) ?? (throw StateError('lost'));
  }
}

/// How many once-a-minute records the board stored between [since] and
/// [until], counted by Firestore (about two reads a day of records).
Future<int?> countReadings(
  DateTime since,
  DateTime until, {
  String labId = 'lab-b03',
}) async {
  if (Firebase.apps.isEmpty) return null;
  final result = await FirebaseFirestore.instance
      .collection('labs/$labId/readings')
      .where('recordedAt', isGreaterThanOrEqualTo: Timestamp.fromDate(since))
      .where('recordedAt', isLessThan: Timestamp.fromDate(until))
      .count()
      .get();
  return result.count;
}
