import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/camera_records.dart';
import '../logic/lab_time.dart';
import '../models/device_reading.dart';
import '../models/lab_records.dart';
import '../state/lab_state.dart';
import '../theme/app_theme.dart';
import '../widgets/alarm_photo_list.dart';
import '../widgets/camera_view.dart';
import '../widgets/live_camera_view.dart';
import '../widgets/occupancy_strip.dart';
import '../widgets/ui_kit.dart';
import 'alert_report_screen.dart';

/// The one camera on the board: live on the lab's Wi-Fi, otherwise the last
/// photo. Underneath: who was in the room today and the last alarm's photo.
class CameraScreen extends StatefulWidget {
  const CameraScreen({super.key});

  @override
  State<CameraScreen> createState() => _CameraScreenState();
}

class _CameraScreenState extends State<CameraScreen> {
  /// The newest live picture, when live view is running.
  Uint8List? _liveFrame;

  /// The kept photos, followed once for as long as the page is open (a
  /// list item rebuilt on scrolling must not listen again).
  KeptPhoto? _alarm;
  List<KeptPhoto> _alarms = const [];
  final List<StreamSubscription<Object?>> _watching = [];

  @override
  void initState() {
    super.initState();
    _watching
      ..add(watchKeptPhoto('alarm').listen((p) => setState(() => _alarm = p)))
      ..add(watchAlarmPhotos().listen((l) => setState(() => _alarms = l)));
  }

  @override
  void dispose() {
    for (final w in _watching) {
      w.cancel();
    }
    super.dispose();
  }

  /// Every alarm's photo, the newest first. Alarms from before each photo
  /// was kept have only the last one.
  List<KeptPhoto> get _alarmList {
    final last = _alarm;
    if (last == null || _alarms.any((p) => p.eventId == last.eventId)) {
      return _alarms;
    }
    return [last, ..._alarms];
  }

  Uint8List? _current(LabState lab) => _liveFrame ?? lab.photo?.bytes;

  void _enlarge() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => const _FullView(),
      ),
    );
  }

  Future<void> _save(LabState lab) async {
    final messenger = ScaffoldMessenger.of(context);
    final bytes = _current(lab);
    if (bytes == null) return;
    final w = LabTime.wall(lab.now);
    final name =
        'lab-${LabTime.key(w)}-${LabTime.two(w.hour)}${LabTime.two(w.minute)}.jpg';
    try {
      await FilePicker.saveFile(
        dialogTitle: 'Save picture',
        fileName: name,
        bytes: bytes,
        mimeType: 'image/jpeg',
      );
    } catch (error) {
      debugPrint('Picture not saved: $error');
      showMessage(messenger, 'Could not save the picture.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final lab = LabScope.of(context);
    final url = lab.online ? lab.status?.cameraUrl : null;
    final photo = PhotoView(photo: lab.photo, now: lab.now);
    final hasPicture = _current(lab) != null || url != null;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Room camera'),
        actions: [
          IconButton(
            tooltip: 'Save picture',
            onPressed: _current(lab) == null ? null : () => _save(lab),
            icon: const Icon(Icons.download_outlined),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
          children: [
            Semantics(
              button: hasPicture,
              label: hasPicture ? 'Enlarge the picture' : null,
              child: GestureDetector(
                onTap: hasPicture ? _enlarge : null,
                child: Stack(
                  children: [
                    if (url == null)
                      photo
                    else
                      LiveCameraView(
                        key: ValueKey(url),
                        url: url,
                        fallback: photo,
                        onFrame: (frame) => _liveFrame = frame,
                        onStopped: () => _liveFrame = null,
                      ),
                    if (hasPicture)
                      const Positioned(
                        top: 8,
                        right: 8,
                        child: _Badge(
                          icon: Icons.zoom_out_map,
                          text: 'Tap to enlarge',
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),
            const _PeopleToday(),
            const SizedBox(height: 20),
            SectionCard(
              title: 'Alarm photos',
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
              children: [
                if (_alarmList.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      children: [
                        Icon(
                          Icons.local_fire_department_outlined,
                          color: AppTheme.muted(context),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'No alarm photo yet.',
                            style: TextStyle(color: AppTheme.muted(context)),
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  AlarmPhotoList(
                    photos: _alarmList,
                    alerts: lab.alerts,
                    now: lab.now,
                    onOpen: (id) => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => AlertReportScreen(alertId: id),
                      ),
                    ),
                    onEnlarge: (p) => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        fullscreenDialog: true,
                        builder: (_) => _FullView(fixed: p.bytes),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// When the room had someone in it today, from the board's minute records
/// (radar or PIR), between opening time and now.
class _PeopleToday extends StatefulWidget {
  const _PeopleToday();

  @override
  State<_PeopleToday> createState() => _PeopleTodayState();
}

class _PeopleTodayState extends State<_PeopleToday> {
  Future<List<DeviceReading>>? _today;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_today != null) return;
    final now = DateTime.now();
    _today = TodayReadings.load(DateTime(now.year, now.month, now.day));
  }

  @override
  Widget build(BuildContext context) {
    final lab = LabScope.of(context);
    final theme = Theme.of(context);
    return SectionCard(
      title: 'People in the room today',
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
      children: [
        FutureBuilder<List<DeviceReading>>(
          future: _today,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const SizedBox(
                height: 56,
                child: Center(child: CircularProgressIndicator()),
              );
            }
            final records = snap.data ?? const <DeviceReading>[];
            final day = occupancyMinutes(records);
            final nowMinute = LabTime.minuteOf(lab.labNow);
            final (from, to) = stripRange(
              day,
              openFrom: lab.settings.openFromMinute,
              openTo: lab.settings.openToMinute,
              now: nowMinute,
            );
            final inUse = day.values.where((v) => v).length;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  records.isEmpty
                      ? 'No records yet today.'
                      : 'In use ${LabTime.hours(inUse)}',
                  style: theme.textTheme.titleMedium,
                ),
                const SizedBox(height: 10),
                OccupancyStrip(
                  minutes: day,
                  from: from,
                  to: to,
                  now: nowMinute,
                ),
                const SizedBox(height: 8),
                const OccupancyKey(),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0xB3000000),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: Colors.white),
            const SizedBox(width: 6),
            Text(
              text,
              style: const TextStyle(color: Colors.white, fontSize: 13),
            ),
          ],
        ),
      ),
    );
  }
}

/// The camera full screen, turned sideways so it is as big as the phone
/// allows; pinch or double-tap to zoom. The readings sit in a corner, with
/// anything wrong in red, so nobody has to leave the picture to check.
class _FullView extends StatefulWidget {
  const _FullView({this.fixed});

  /// A kept photo to show instead of the camera.
  final Uint8List? fixed;

  @override
  State<_FullView> createState() => _FullViewState();
}

class _FullViewState extends State<_FullView> {
  final _zoom = TransformationController();
  TapDownDetails? _lastTap;
  bool _sideways = true;

  @override
  void initState() {
    super.initState();
    _turn(sideways: true);
  }

  @override
  void dispose() {
    // Back to however the phone is held.
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    _zoom.dispose();
    super.dispose();
  }

  void _turn({required bool sideways}) {
    _sideways = sideways;
    SystemChrome.setPreferredOrientations(
      sideways
          ? const [
              DeviceOrientation.landscapeLeft,
              DeviceOrientation.landscapeRight,
            ]
          : const [DeviceOrientation.portraitUp],
    );
    SystemChrome.setEnabledSystemUIMode(
      sideways ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
    );
  }

  void _toggleZoom() {
    final tap = _lastTap;
    if (tap == null) return;
    if (_zoom.value.getMaxScaleOnAxis() > 1.01) {
      _zoom.value = Matrix4.identity();
      return;
    }
    const scale = 2.5;
    final p = tap.localPosition;
    _zoom.value = Matrix4.identity()
      ..translateByDouble(-p.dx * (scale - 1), -p.dy * (scale - 1), 0, 1)
      ..scaleByDouble(scale, scale, 1, 1);
  }

  @override
  Widget build(BuildContext context) {
    final lab = LabScope.of(context);
    final fixed = widget.fixed;
    final url = lab.online ? lab.status?.cameraUrl : null;
    final Widget picture;
    if (fixed != null) {
      picture = Image.memory(fixed, fit: BoxFit.contain, gaplessPlayback: true);
    } else if (url != null) {
      picture = LiveCameraView(
        url: url,
        fallback: PhotoView(photo: lab.photo, now: lab.now),
      );
    } else if (lab.photo case final CameraPhoto photo) {
      picture = Image.memory(
        photo.bytes,
        fit: BoxFit.contain,
        gaplessPlayback: true,
      );
    } else {
      picture = const Icon(Icons.photo_camera_outlined, color: Colors.white54);
    }

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              onDoubleTapDown: (d) => _lastTap = d,
              onDoubleTap: _toggleZoom,
              child: InteractiveViewer(
                transformationController: _zoom,
                minScale: 1,
                maxScale: 6,
                child: Center(child: picture),
              ),
            ),
          ),
          if (fixed == null)
            const Positioned(
              top: 12,
              left: 12,
              child: SafeArea(child: _Readings()),
            ),
          Positioned(
            top: 8,
            right: 8,
            child: SafeArea(
              child: Row(
                children: [
                  _RoundButton(
                    icon: _sideways
                        ? Icons.stay_current_portrait
                        : Icons.stay_current_landscape,
                    tooltip: _sideways ? 'Upright' : 'Sideways',
                    onPressed: () =>
                        setState(() => _turn(sideways: !_sideways)),
                  ),
                  const SizedBox(width: 8),
                  _RoundButton(
                    icon: Icons.close,
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0x99000000),
      shape: const CircleBorder(),
      child: IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        icon: Icon(icon, color: Colors.white),
      ),
    );
  }
}

/// Temperature, humidity and light in small type; anything wrong apart, in
/// red.
class _Readings extends StatelessWidget {
  const _Readings();

  @override
  Widget build(BuildContext context) {
    final lab = LabScope.of(context);
    final status = lab.online ? lab.status : null;
    final t = status?.temperatureC;
    final h = status?.humidityPercent;
    final normal = [
      if (t != null) '${t.toStringAsFixed(1)} °C',
      if (h != null) '${h.toStringAsFixed(0)}%',
    ];
    final wrong = [
      if (!lab.online) 'Board offline',
      for (final a in lab.urgent) a.title,
    ];
    const small = TextStyle(color: Colors.white, fontSize: 13, height: 1.3);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (normal.isNotEmpty)
          _Plate(
            color: const Color(0x99000000),
            child: Text(normal.join('  ·  '), style: small),
          ),
        for (final w in wrong) ...[
          const SizedBox(height: 4),
          _Plate(
            color: const Color(0xCCB3261E),
            child: Text(w, style: small.copyWith(fontWeight: FontWeight.w600)),
          ),
        ],
      ],
    );
  }
}

class _Plate extends StatelessWidget {
  const _Plate({required this.color, required this.child});

  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: child,
      ),
    );
  }
}
