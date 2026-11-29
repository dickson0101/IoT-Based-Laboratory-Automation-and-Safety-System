import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../models/lab_records.dart';
import 'camera_view.dart';

/// The camera as near-live video: fetches a fresh picture from the board
/// one after another while it is on screen, a few frames a second.
///
/// The pictures come straight from the board over the local network, not
/// through the cloud, so this only works on the same Wi-Fi as the board.
/// When the board cannot be reached it shows [fallback], the photo stored in
/// the cloud with its time, and says why.
class LiveCameraView extends StatefulWidget {
  const LiveCameraView({
    super.key,
    required this.url,
    required this.fallback,
    this.onFrame,
    this.onStopped,
  });

  final String url;
  final Widget fallback;

  /// Each new picture, for enlarging, saving or asking AI about it.
  final ValueChanged<Uint8List>? onFrame;

  /// Live pictures stopped: the stored photo is what is shown.
  final VoidCallback? onStopped;

  @override
  State<LiveCameraView> createState() => _LiveCameraViewState();
}

class _LiveCameraViewState extends State<LiveCameraView> {
  final _client = http.Client();
  Uint8List? _frame;
  bool _unreachable = false;
  bool _running = true;

  /// A short pause between frames keeps the board's web server responsive
  /// for the cloud uploads it also has to do.
  static const _gap = Duration(milliseconds: 150);

  @override
  void initState() {
    super.initState();
    _loop();
  }

  @override
  void dispose() {
    _running = false;
    _client.close();
    super.dispose();
  }

  Future<void> _loop() async {
    var failures = 0;
    while (_running) {
      try {
        final response = await _client
            .get(Uri.parse(widget.url))
            .timeout(const Duration(seconds: 4));
        if (!_running) return;
        if (response.statusCode == 200 && response.bodyBytes.isNotEmpty) {
          failures = 0;
          setState(() {
            _frame = response.bodyBytes;
            _unreachable = false;
          });
          widget.onFrame?.call(response.bodyBytes);
        } else {
          failures++;
        }
      } catch (_) {
        failures++;
      }
      if (!_running) return;
      // One missed picture already means it is not live any more.
      if (failures >= 1 && _frame != null) {
        setState(() => _frame = null);
        widget.onStopped?.call();
      }
      if (failures >= 2 && !_unreachable) {
        setState(() => _unreachable = true);
      }
      // Back off while the board is out of reach instead of hammering it.
      await Future<void>.delayed(
        _unreachable ? const Duration(seconds: 3) : _gap,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final frame = _frame;
    if (frame != null) {
      return PictureFrame(
        bytes: CameraPhoto(bytes: frame, takenAt: null),
        caption: 'Live from the board',
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        widget.fallback,
        if (_unreachable)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text('Live view needs the same Wi-Fi as the board.'),
          ),
      ],
    );
  }
}
