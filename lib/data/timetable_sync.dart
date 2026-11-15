import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../models/lab_models.dart';
import '../state/lab_state.dart';

/// Keeps the weekly timetable in Firestore at `labs/{labId}/timetable/week`.
///
/// The whole week is one document, so opening the app costs one read rather
/// than one per class. Edits and imports made here are written back; edits
/// made on another phone arrive through the listener.
class TimetableSync {
  TimetableSync(this._state, {this.labId = 'lab-b03'});

  final LabState _state;
  final String labId;

  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _subscription;

  /// The week as last stored, to tell whether a local change needs writing;
  /// null until the first snapshot.
  String? _stored;

  DocumentReference<Map<String, dynamic>> get _doc =>
      FirebaseFirestore.instance.doc('labs/$labId/timetable/week');

  void start() {
    _subscription ??= _doc.snapshots().listen(_onSnapshot, onError: _onError);
    _state.addListener(_pushChanges);
  }

  void stop() {
    _subscription?.cancel();
    _subscription = null;
    _state.removeListener(_pushChanges);
    _stored = null;
  }

  void _onSnapshot(DocumentSnapshot<Map<String, dynamic>> snapshot) {
    final entries = snapshot.data()?['entries'] as List<dynamic>? ?? const [];
    final week = <int, List<ScheduleEntry>>{};
    for (final raw in entries) {
      if (raw is! Map<String, dynamic>) continue;
      final day = (raw['day'] as num?)?.toInt();
      if (day == null || day < 0 || day > 6) continue;
      (week[day] ??= []).add(_fromMap(raw));
    }
    _stored = _signature(week);
    if (_stored != _signature(_state.schedule)) _state.setSchedule(week);
  }

  void _pushChanges() {
    if (_stored == null) return; // wait for the first snapshot
    final current = _signature(_state.schedule);
    if (current == _stored) return;
    _stored = current;
    _doc
        .set({
          'entries': [
            for (final day in _state.schedule.entries)
              for (final e in day.value) _toMap(day.key, e),
          ],
          'updatedAt': FieldValue.serverTimestamp(),
        })
        .catchError((Object error) {
          debugPrint('Could not save the timetable: $error');
          _stored = null; // try again on the next change
        });
  }

  /// A cheap fingerprint of the week, to compare without deep equality.
  static String _signature(Map<int, List<ScheduleEntry>> week) => [
    for (final day in (week.keys.toList()..sort()))
      for (final e in week[day]!)
        '$day|${e.id}|${e.subject}|${e.startTime}|${e.endTime}|'
            '${e.lecturer}|${e.group}|${e.enrolled}',
  ].join('\n');

  static Map<String, dynamic> _toMap(int day, ScheduleEntry e) => {
    'day': day,
    'id': e.id,
    'subject': e.subject,
    'start': e.startTime,
    'end': e.endTime,
    'lecturer': e.lecturer,
    'room': e.room,
    'group': e.group,
    'enrolled': e.enrolled,
  };

  static ScheduleEntry _fromMap(Map<String, dynamic> m) => ScheduleEntry(
    id: m['id'] as String? ?? 'sch-${m.hashCode}',
    subject: m['subject'] as String? ?? '',
    startTime: m['start'] as String? ?? '9:00 AM',
    endTime: m['end'] as String? ?? '10:00 AM',
    lecturer: m['lecturer'] as String? ?? '',
    room: m['room'] as String? ?? '',
    status: ScheduleStatus.upcoming,
    group: m['group'] as String?,
    enrolled: (m['enrolled'] as num?)?.toInt(),
  );

  void _onError(Object error) {
    debugPrint('Timetable sync stopped: $error');
    _subscription = null;
  }
}
