import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';

import '../logic/report.dart';

/// The board's daily numbers from [from] up to (not including) [until], both
/// "yyyy-mm-dd": one small read a day. Empty without Firebase.
Future<List<DayStat>> loadDayStats(
  String from,
  String until, {
  String labId = 'lab-b03',
}) async {
  if (Firebase.apps.isEmpty) return const [];
  final snapshot = await FirebaseFirestore.instance
      .collection('labs/$labId/dailyStats')
      .where('date', isGreaterThanOrEqualTo: from)
      .where('date', isLessThan: until)
      .get();
  return [for (final doc in snapshot.docs) DayStat.fromMap(doc.data())];
}
