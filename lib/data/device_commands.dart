import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../models/lab_models.dart';
import '../state/lab_state.dart';

/// Sends the wanted state of the physical outputs to the controller.
///
/// Whenever the main lighting or the air conditioner changes in [LabState],
/// whether by a person or by the automation rules, the new state is written to
/// `labs/{labId}/control/outputs`. The ESP32 reads that document every few
/// seconds and switches the demonstration LED and the fan relay to match.
class DeviceCommandWriter {
  DeviceCommandWriter(this._state, {this.labId = 'lab-b03'});

  final LabState _state;
  final String labId;

  /// Which app equipment drives which physical output on the prototype board.
  static const lightEquipmentId = 'eq-main-light';
  static const fanEquipmentId = 'eq-aircon';

  bool _running = false;
  bool? _sentLed;
  bool? _sentFan;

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
    _sentLed = null;
    _sentFan = null;
  }

  bool? _isOn(String id) {
    for (final EquipmentItem item in _state.equipment) {
      if (item.id == id) return item.isOn;
    }
    return null;
  }

  void _onStateChanged() {
    final led = _isOn(lightEquipmentId);
    final fan = _isOn(fanEquipmentId);
    if (led == null || fan == null) return;
    // The state notifies for every reading; only write when an output changed.
    if (led == _sentLed && fan == _sentFan) return;
    _sentLed = led;
    _sentFan = fan;

    FirebaseFirestore.instance
        .doc('labs/$labId/control/outputs')
        .set({
          'ledOn': led,
          'fanOn': fan,
          'requestedBy': _state.currentUser.name,
          'requestedAt': FieldValue.serverTimestamp(),
        })
        .catchError((Object error) {
          debugPrint('Could not send output command: $error');
          // Forget what was sent so the next change tries again.
          _sentLed = null;
          _sentFan = null;
        });
  }
}
