import 'package:flutter/material.dart';

import '../state/lab_state.dart';
import '../widgets/camera_view.dart';
import '../widgets/live_camera_view.dart';

/// The one camera on the board: live on the lab's Wi-Fi, otherwise the last
/// photo and when it was taken.
class CameraScreen extends StatelessWidget {
  const CameraScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final lab = LabScope.of(context);
    final url = lab.online ? lab.status?.cameraUrl : null;
    final photo = PhotoView(photo: lab.photo, now: lab.now);

    return Scaffold(
      appBar: AppBar(title: const Text('Room camera')),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (url == null)
              photo
            else
              LiveCameraView(key: ValueKey(url), url: url, fallback: photo),
          ],
        ),
      ),
    );
  }
}
