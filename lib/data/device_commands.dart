import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../state/lab_state.dart';

/// Sends the wanted state of every wired output to the controller.
///
/// Whenever a device changes in [LabState], whether by a person or by the
/// automation rules, the on/off state of each output slot is written to
/// `labs/{labId}/control/outputs` as `{"slots": {"1": true, "4": false}}`.
/// The ESP32 reads that one document every few seconds and switches its
/// slots to match, so it never needs to know device names: a new device only
/// has to be given a free slot.
class DeviceCommandWriter {
  DeviceCommandWriter(this._state, {this.labId = 'lab-b03'});

  final LabState _state;
  final String labId;

  bool _running = false;
  Map<String, bool>? _sent;

  void start() {
    if (_running) return;
    _running = true;
    _state.addListener(_onStateChanged);
    _onStateChanged(); // bring the board in line straight after sign-in
  }

  void stop() {
    if (!_running) return;
    _running = false;
    _state.removeListener(_onStateChanged);
    _sent = null;
  }

  void _onStateChanged() {
    final slots = <String, bool>{
      for (final item in _state.equipment)
        if (item.slot case final slot?) '$slot': item.isOn,
    };
    // The state notifies for every reading; only write when an output changed.
    if (mapEquals(slots, _sent)) return;
    _sent = slots;

    FirebaseFirestore.instance
        .doc('labs/$labId/control/outputs')
        .set({
          'slots': slots,
          'requestedBy': _state.currentUser.name,
          'requestedAt': FieldValue.serverTimestamp(),
        })
        .catchError((Object error) {
          debugPrint('Could not send output command: $error');
          _sent = null; // try again on the next change
        });
  }
}
