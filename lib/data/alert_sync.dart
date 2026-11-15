import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../models/lab_models.dart';
import '../state/lab_state.dart';

/// Keeps the alert list in Firestore at `labs/{labId}/alerts`.
///
/// Alerts raised from the live readings are written there, and every phone
/// reads the same list, so an alert one technician acknowledges shows as
/// handled for everybody, with who did it and when. It also keeps a record
/// of past alerts for the History page.
class AlertSync {
  AlertSync(this._state, {this.labId = 'lab-b03'});

  final LabState _state;
  final String labId;

  /// Older alerts stay in Firestore but are not loaded, to keep reads low.
  static const _loadLimit = 50;

  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _subscription;

  /// What Firestore holds for each alert id, to tell what changed locally;
  /// null until the first snapshot.
  Map<String, String>? _stored;

  CollectionReference<Map<String, dynamic>> get _alerts =>
      FirebaseFirestore.instance.collection('labs/$labId/alerts');

  void start() {
    _subscription ??= _alerts
        .orderBy('createdAt', descending: true)
        .limit(_loadLimit)
        .snapshots()
        .listen(_onSnapshot, onError: _onError);
    _state.addListener(_pushChanges);
  }

  void stop() {
    _subscription?.cancel();
    _subscription = null;
    _state.removeListener(_pushChanges);
    _stored = null;
  }

  void _onSnapshot(QuerySnapshot<Map<String, dynamic>> snapshot) {
    final alerts = [for (final doc in snapshot.docs) _fromDoc(doc)];
    _stored = {for (final a in alerts) a.id: _signature(a)};
    _state.syncAlerts(alerts);
  }

  /// Writes alerts raised here, and acknowledgements or resolutions made
  /// here, back to Firestore.
  void _pushChanges() {
    final stored = _stored;
    if (stored == null) return; // wait for the first snapshot

    for (final alert in _state.alerts) {
      if (alert.createdAt == null) continue; // demo data, never stored
      final signature = _signature(alert);
      final previous = stored[alert.id];
      if (previous == signature) continue;
      stored[alert.id] = signature;

      final doc = _alerts.doc(alert.id);
      if (previous == null) {
        doc.set(_toDoc(alert)).catchError(_writeFailed);
      } else {
        doc
            .update({
              'acknowledged': alert.acknowledged,
              'acknowledgedBy': alert.acknowledgedBy,
              if (alert.acknowledged)
                'acknowledgedAt': FieldValue.serverTimestamp(),
              'resolved': alert.resolved,
              if (alert.resolved) 'resolvedAt': FieldValue.serverTimestamp(),
            })
            .catchError(_writeFailed);
      }
    }
  }

  /// The parts of an alert that can change after it is raised.
  static String _signature(AlertItem a) =>
      '${a.acknowledged}|${a.acknowledgedBy}|${a.resolved}';

  static Map<String, dynamic> _toDoc(AlertItem a) => {
    'title': a.title,
    'description': a.description,
    'category': a.category.name,
    'level': a.level.name,
    'lab': a.lab,
    'reading': a.reading,
    'createdAt': Timestamp.fromDate(a.createdAt!),
    'acknowledged': a.acknowledged,
    'acknowledgedBy': a.acknowledgedBy,
    'resolved': a.resolved,
  };

  static AlertItem _fromDoc(QueryDocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data();
    final createdAt =
        (d['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now();
    return AlertItem(
      id: doc.id,
      title: d['title'] as String? ?? 'Alert',
      description: d['description'] as String? ?? '',
      category: AlertCategory.values.firstWhere(
        (c) => c.name == d['category'],
        orElse: () => AlertCategory.safety,
      ),
      level: StatusLevel.values.firstWhere(
        (l) => l.name == d['level'],
        orElse: () => StatusLevel.warning,
      ),
      lab: d['lab'] as String? ?? '',
      timestamp: LabState.clockLabel(createdAt),
      reading: d['reading'] as String? ?? '',
      acknowledged: d['acknowledged'] == true,
      resolved: d['resolved'] == true,
      createdAt: createdAt,
      acknowledgedBy: d['acknowledgedBy'] as String?,
    );
  }

  void _onError(Object error) {
    debugPrint('Alert list stopped: $error');
    _subscription = null;
  }

  void _writeFailed(Object error) {
    debugPrint('Could not save an alert: $error');
  }
}
