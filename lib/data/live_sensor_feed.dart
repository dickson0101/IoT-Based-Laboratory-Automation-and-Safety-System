import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../models/device_reading.dart';
import '../state/lab_state.dart';

/// Passes the controller's latest readings from Firestore into [LabState].
///
/// The ESP32 overwrites one document every 10 seconds; listening to it means
/// the dashboard updates on its own without polling.
class LiveSensorFeed {
  LiveSensorFeed(this._state, {this.labId = 'lab-b03'});

  final LabState _state;
  final String labId;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _subscription;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _camera;

  void start() {
    _subscription ??= FirebaseFirestore.instance
        .doc('labs/$labId/status/live')
        .snapshots()
        .listen(_onSnapshot, onError: _onError);
    // The board replaces this photo every 15 seconds.
    _camera ??= FirebaseFirestore.instance
        .doc('labs/$labId/camera/latest')
        .snapshots()
        .listen(_onCameraSnapshot, onError: _onError);
  }

  void stop() {
    _subscription?.cancel();
    _subscription = null;
    _camera?.cancel();
    _camera = null;
  }

  void _onCameraSnapshot(DocumentSnapshot<Map<String, dynamic>> snapshot) {
    final data = snapshot.data();
    final jpeg = data?['jpeg'];
    if (data == null || jpeg is! Blob) return;
    _state.applyCameraSnapshot(
      jpeg.bytes,
      capturedAt:
          (data['capturedAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
      width: (data['width'] as num?)?.toInt() ?? 0,
      height: (data['height'] as num?)?.toInt() ?? 0,
    );
  }

  void _onSnapshot(DocumentSnapshot<Map<String, dynamic>> snapshot) {
    final data = snapshot.data();
    if (data == null) return; // the controller has not uploaded yet
    final recordedAt = (data['recordedAt'] as Timestamp?)?.toDate();
    _state.cameraLiveUrl = data['cameraUrl'] as String?;
    _state.applyDeviceReading(
      DeviceReading.fromMap(data, recordedAt: recordedAt ?? DateTime.now()),
    );
  }

  void _onError(Object error) {
    // Usually a security rule refusing a signed-out user. Keep the last values.
    debugPrint('Live sensor feed stopped: $error');
    _subscription = null;
    _camera = null;
  }
}
