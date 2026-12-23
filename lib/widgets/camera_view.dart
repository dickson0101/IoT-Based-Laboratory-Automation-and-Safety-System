import 'package:flutter/material.dart';

import '../logic/lab_time.dart';
import '../models/lab_records.dart';
import '../theme/app_theme.dart';

/// The board's latest photo, always with the time it was taken.
///
/// It never says "live": that word is only for `LiveCameraView`, and only
/// while pictures are really arriving.
class PhotoView extends StatelessWidget {
  const PhotoView({
    super.key,
    required this.photo,
    required this.now,
    this.aspectRatio = 4 / 3,
    this.eventAt,
  });

  final CameraPhoto? photo;
  final DateTime now;
  final double aspectRatio;

  /// When set, says if the photo is from before this moment.
  final DateTime? eventAt;

  @override
  Widget build(BuildContext context) {
    final picture = photo;
    final takenAt = picture?.takenAt;
    var caption = takenAt == null
        ? (picture == null ? 'No photo yet' : 'Photo time unknown')
        : 'Photo taken ${LabTime.stamp(takenAt, now)}';
    final event = eventAt;
    if (takenAt != null && event != null && takenAt.isBefore(event)) {
      caption += ', before the alarm';
    }
    return PictureFrame(
      aspectRatio: aspectRatio,
      bytes: picture,
      caption: caption,
    );
  }
}

/// A dark plate with a picture and a caption that never overlaps the edge.
class PictureFrame extends StatelessWidget {
  const PictureFrame({
    super.key,
    required this.bytes,
    required this.caption,
    this.aspectRatio = 4 / 3,
  });

  final CameraPhoto? bytes;
  final String caption;
  final double aspectRatio;

  @override
  Widget build(BuildContext context) {
    final picture = bytes;
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
      child: AspectRatio(
        aspectRatio: aspectRatio,
        child: ColoredBox(
          color: const Color(0xFF13171D),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (picture != null)
                Image.memory(
                  picture.bytes,
                  fit: BoxFit.contain,
                  // Keep the old photo on screen while the next one decodes.
                  gaplessPlayback: true,
                  semanticLabel: 'The lab camera',
                  errorBuilder: (_, _, _) => const Center(
                    child: Icon(
                      Icons.broken_image_outlined,
                      color: Colors.white70,
                    ),
                  ),
                )
              else
                const Center(
                  child: Icon(
                    Icons.photo_camera_outlined,
                    size: 32,
                    color: Colors.white70,
                  ),
                ),
              Align(
                alignment: Alignment.bottomCenter,
                child: Container(
                  width: double.infinity,
                  color: const Color(0xB3000000),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  child: Text(
                    caption,
                    style: const TextStyle(color: Colors.white, fontSize: 14),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
