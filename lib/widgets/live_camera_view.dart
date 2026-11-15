import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../models/lab_models.dart';
import 'camera_view.dart';

/// The camera as near-live video: fetches a fresh picture from the board
/// one after another while it is on screen, a few frames a second.
///
/// The pictures come straight from the board over the local network, not
/// through the cloud, so this only works on the same Wi-Fi as the board.
/// When the board cannot be reached it falls back to [fallback], the latest
/// photo stored in the cloud, and says why.
class LiveCameraView extends StatefulWidget {
  const LiveCameraView({
    super.key,
    required this.url,
    required this.fallback,
    this.aspectRatio = 16 / 9,
  });

  final String url;
  final CameraFeed fallback;
  final double aspectRatio;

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
  static const _gap = Duration(milliseconds: 40);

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
        } else {
          failures++;
        }
      } catch (_) {
        failures++;
      }
      if (!_running) return;
      if (failures >= 3 && !_unreachable) {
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
    final live = frame != null && !_unreachable;
    final base = widget.fallback;
    final feed = live
        ? CameraFeed(
            id: base.id,
            name: base.name,
            zone: base.zone,
            state: CameraState.live,
            lastFrame: 'live',
            resolution: base.resolution,
            framesPerSecond: base.framesPerSecond,
            snapshot: frame,
          )
        : base;

    // The note sits on the picture rather than under it, so the view keeps
    // its aspect ratio and fits a fullscreen page without overflowing.
    return Stack(
      children: [
        CameraSurface(feed: feed, aspectRatio: widget.aspectRatio),
        if (_unreachable)
          Positioned(
            left: 10,
            right: 10,
            bottom: 10,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.6),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Text(
                'Live view needs the same Wi-Fi as the board. Showing the '
                'last photo from the cloud.',
                style: TextStyle(color: Colors.white, fontSize: 13),
              ),
            ),
          ),
      ],
    );
  }
}
