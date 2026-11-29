import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';

import '../models/device_reading.dart';
import 'reading_history.dart';

/// A photo the board kept on its own: `camera/alarm` (the latest alarm's)
/// or `camera/closing` (the latest closing check's, with its result).
class KeptPhoto {
  const KeptPhoto({
    required this.bytes,
    required this.takenAt,
    this.eventId,
    this.result,
    this.items = const [],
    this.demo = false,
  });

  final Uint8List bytes;
  final DateTime? takenAt;

  /// The alarm it belongs to (alarm photo).
  final String? eventId;

  /// Closing check: "found", "clear" or "unavailable".
  final String? result;

  /// Closing check: what AI saw left out, e.g. "Soldering iron (bench)".
  final List<String> items;
  final bool demo;

  static KeptPhoto? fromMap(Map<String, dynamic>? d) {
    final jpeg = d?['jpeg'];
    if (d == null || jpeg is! Blob) return null;
    final at = d['capturedAt'];
    return KeptPhoto(
      bytes: jpeg.bytes,
      takenAt: at is Timestamp ? at.toDate() : null,
      eventId: d['eventId'] is String ? d['eventId'] as String : null,
      result: d['result'] is String ? d['result'] as String : null,
      items: [
        if (d['items'] case final List<dynamic> list)
          for (final e in list)
            if (e is String && e.isNotEmpty) e,
      ],
      demo: d['demo'] == true,
    );
  }
}

/// Follows `camera/{name}` while the Camera page is open; empty without
/// Firebase (tests and the preview).
Stream<KeptPhoto?> watchKeptPhoto(String name, {String labId = 'lab-b03'}) {
  if (Firebase.apps.isEmpty) return Stream.value(null);
  return FirebaseFirestore.instance
      .doc('labs/$labId/camera/$name')
      .snapshots()
      .map((s) => KeptPhoto.fromMap(s.data()));
}

/// Today's once-a-minute records, kept for this app run: each call loads
/// only what arrived since the last one, so opening the Camera page again
/// costs a few reads, not 1,440.
class TodayReadings {
  TodayReadings._();

  static String? _day;
  static final List<DeviceReading> _records = [];
  static DateTime? _upTo;

  static Future<List<DeviceReading>> load(DateTime midnight) async {
    final day = midnight.toIso8601String();
    if (_day != day) {
      _day = day;
      _records.clear();
      _upTo = null;
    }
    final since = _upTo ?? midnight;
    final fresh = await loadReadings(since: since);
    for (final r in fresh) {
      if (_upTo == null || r.recordedAt.isAfter(_upTo!)) _records.add(r);
    }
    if (_records.isNotEmpty) _upTo = _records.last.recordedAt;
    return List.unmodifiable(_records);
  }
}
