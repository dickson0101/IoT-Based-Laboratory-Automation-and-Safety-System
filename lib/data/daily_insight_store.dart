import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';

/// One day's note (A3), stored at `labs/{lab}/insights/{yyyy-mm-dd}`, with
/// the numbers it was written from (see AiReports.dayStats).
class DailyInsight {
  const DailyInsight(this.text, [this.stats = const {}, this.day = '']);

  final String text;
  final Map<String, int> stats;

  /// "2026-11-28"; empty when not known.
  final String day;

  static DailyInsight? fromMap(String day, Map<String, dynamic>? d) {
    final text = d?['text'];
    if (text is! String || text.isEmpty) return null;
    final raw = d?['stats'];
    return DailyInsight(text, {
      if (raw is Map)
        for (final e in raw.entries)
          if (e.key is String && e.value is num)
            e.key as String: (e.value as num).toInt(),
    }, day);
  }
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
  return DailyInsight.fromMap(day, snapshot.data());
}

/// Every saved note, newest first, for the History download.
Future<List<DailyInsight>> loadAllInsights({String labId = 'lab-b03'}) async {
  if (Firebase.apps.isEmpty) return const [];
  final snapshot = await _insights(labId)
      .orderBy(FieldPath.documentId, descending: true)
      .limit(366)
      .get();
  return [
    for (final doc in snapshot.docs) ?DailyInsight.fromMap(doc.id, doc.data()),
  ];
}

/// Saves [text] as the note for [day] unless someone else's is already
/// there, and returns whichever is kept: one note a day, written once.
Future<DailyInsight> saveInsightOnce(
  String day,
  String text, {
  Map<String, int> stats = const {},
  required String byId,
  required String model,
  String labId = 'lab-b03',
}) async {
  final doc = _insights(labId).doc(day);
  try {
    return await FirebaseFirestore.instance.runTransaction((tx) async {
      final existing = await tx.get(doc);
      final kept = DailyInsight.fromMap(day, existing.data());
      if (kept != null) return kept;
      tx.set(doc, {
        'text': text,
        'stats': stats,
        'createdAt': FieldValue.serverTimestamp(),
        'byId': byId,
        'model': model,
      });
      return DailyInsight(text, stats, day);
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
