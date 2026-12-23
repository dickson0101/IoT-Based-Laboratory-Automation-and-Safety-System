import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';

import '../models/device_reading.dart';

/// Loads the once-a-minute records the ESP32 stores at `labs/{labId}/readings`.
///
/// Returns an empty list when Firebase is not set up (tests and the local
/// preview), so the History page shows its empty state instead of failing.
Future<List<DeviceReading>> loadReadings({
  required DateTime since,
  DateTime? until,
  String labId = 'lab-b03',
}) async {
  if (Firebase.apps.isEmpty) return [];
  var query = FirebaseFirestore.instance
      .collection('labs/$labId/readings')
      .where('recordedAt', isGreaterThanOrEqualTo: Timestamp.fromDate(since));
  if (until != null) {
    query = query.where('recordedAt', isLessThan: Timestamp.fromDate(until));
  }
  final snapshot = await query.orderBy('recordedAt').get();
  return [
    for (final doc in snapshot.docs)
      if (doc.data()['recordedAt'] case final Timestamp at)
        DeviceReading.fromMap(doc.data(), recordedAt: at.toDate()),
  ];
}
