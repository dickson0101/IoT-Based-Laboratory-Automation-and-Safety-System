import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../models/lab_models.dart';
import '../state/lab_state.dart';

/// Keeps the lab's device list in Firestore at `labs/{labId}/devices`.
///
/// This is what lets an administrator add a newly wired light or fan from
/// the app without changing the controller's program: the device is stored
/// here with the output slot it is wired to, and the command writer switches
/// that slot. Devices added or removed in the app are written here; changes
/// made on another phone arrive through the same listener.
class DeviceRegistry {
  DeviceRegistry(this._state, {this.labId = 'lab-b03'});

  final LabState _state;
  final String labId;

  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _subscription;

  /// Device ids as last seen in Firestore; null until the first snapshot.
  Set<String>? _stored;

  CollectionReference<Map<String, dynamic>> get _devices =>
      FirebaseFirestore.instance.collection('labs/$labId/devices');

  void start() {
    _subscription ??= _devices.snapshots().listen(
      _onSnapshot,
      onError: _onError,
    );
    _state.addListener(_pushChanges);
  }

  void stop() {
    _subscription?.cancel();
    _subscription = null;
    _state.removeListener(_pushChanges);
    _stored = null;
  }

  void _onSnapshot(QuerySnapshot<Map<String, dynamic>> snapshot) {
    final firstLoad = _stored == null;
    _stored = {for (final doc in snapshot.docs) doc.id};
    if (snapshot.docs.isEmpty && firstLoad) {
      // A new lab: store the built-in devices so every phone shares them.
      _pushChanges();
      return;
    }
    _state.syncEquipment([
      for (final doc in snapshot.docs) _fromDoc(doc.id, doc.data()),
    ]);
  }

  /// Writes devices added in the app and deletes ones removed in the app.
  void _pushChanges() {
    final stored = _stored;
    if (stored == null) return; // wait for the first snapshot
    final current = {for (final e in _state.equipment) e.id: e};

    for (final item in current.values) {
      if (!stored.contains(item.id)) {
        stored.add(item.id);
        _devices.doc(item.id).set(_toDoc(item)).catchError(_writeFailed);
      }
    }
    for (final id in stored.toList()) {
      if (!current.containsKey(id)) {
        stored.remove(id);
        _devices.doc(id).delete().catchError(_writeFailed);
      }
    }
  }

  static Map<String, dynamic> _toDoc(EquipmentItem item) => {
    'name': item.name,
    'kind': item.kind.name,
    'zone': item.zone,
    'slot': item.slot,
    'setPoint': item.setPoint,
  };

  static EquipmentItem _fromDoc(String id, Map<String, dynamic> data) {
    final kind = DeviceKind.values.firstWhere(
      (k) => k.name == data['kind'],
      orElse: () => DeviceKind.light,
    );
    return EquipmentItem(
      id: id,
      name: data['name'] as String? ?? 'Device',
      icon: kind.icon,
      zone: data['zone'] as String? ?? '',
      isOn: false,
      isAutomatic: true,
      kind: kind,
      slot: (data['slot'] as num?)?.toInt(),
      setPoint: (data['setPoint'] as num?)?.toDouble(),
    );
  }

  void _onError(Object error) {
    debugPrint('Device list stopped: $error');
    _subscription = null;
  }

  void _writeFailed(Object error) {
    debugPrint('Could not save the device list: $error');
  }
}
