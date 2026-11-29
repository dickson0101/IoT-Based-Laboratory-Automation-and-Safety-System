import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/camera_records.dart';
import '../logic/lab_time.dart';
import '../models/device_reading.dart';
import '../models/lab_records.dart';
import '../state/lab_state.dart';
import '../theme/app_theme.dart';
import '../widgets/camera_view.dart';
import '../widgets/live_camera_view.dart';
import '../widgets/ui_kit.dart';
import 'alert_report_screen.dart';
import 'health_screen.dart';

/// The one camera on the board: live on the lab's Wi-Fi, otherwise the last
/// photo. Underneath: who was in the room today, the last alarm's photo and
/// the last closing check.
class CameraScreen extends StatefulWidget {
  const CameraScreen({super.key});

  @override
  State<CameraScreen> createState() => _CameraScreenState();
}

class _CameraScreenState extends State<CameraScreen> {
  /// The newest live picture, when live view is running.
  Uint8List? _liveFrame;

  late final Stream<KeptPhoto?> _alarm = watchKeptPhoto('alarm');
  late final Stream<KeptPhoto?> _closing = watchKeptPhoto('closing');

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
            StreamBuilder<KeptPhoto?>(
              stream: _alarm,
              builder: (context, snap) => _KeptCard(
                title: 'Last alarm photo',
                icon: Icons.local_fire_department_outlined,
                kept: snap.data,
                empty: 'No alarm photo yet.',
                lines: [
                  if (snap.data?.eventId case final id? when id.isNotEmpty)
                    _alarmTitle(lab, id),
                ],
                onOpen: switch (snap.data?.eventId) {
                  final id? when id.isNotEmpty =>
                    () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => AlertReportScreen(alertId: id),
                      ),
                    ),
                  _ => null,
                },
                openLabel: 'Open the alarm',
              ),
            ),
            const SizedBox(height: 16),
            StreamBuilder<KeptPhoto?>(
              stream: _closing,
              builder: (context, snap) {
                final kept = snap.data;
                return _KeptCard(
                  title: 'Closing check',
                  icon: Icons.nightlight_outlined,
                  kept: kept,
                  empty: 'No closing check yet. It runs after the last class.',
                  lines: [
                    if (kept != null)
                      switch (kept.result) {
                        'clear' => 'Nothing left out.',
                        'found' =>
                          '${kept.items.length} thing'
                              '${kept.items.length == 1 ? '' : 's'} left out:',
                        _ => 'AI did not answer; the photo is kept.',
                      },
                    if (kept?.result == 'found')
                      for (final item in kept!.items) '• $item',
                  ],
                  onOpen: kept?.result == 'found'
                      ? () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const HealthScreen(),
                          ),
                        )
                      : null,
                  openLabel: 'Equipment health',
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  String _alarmTitle(LabState lab, String id) {
    for (final a in lab.alerts) {
      if (a.id == id) return a.title;
    }
    return 'Alarm';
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
            final from = lab.settings.openFromMinute.clamp(0, 1439);
            final to =
                (nowMinute > lab.settings.openToMinute
                        ? nowMinute
                        : lab.settings.openToMinute)
                    .clamp(from + 60, 1440);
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
                _Timeline(minutes: day, from: from, to: to, now: nowMinute),
                const SizedBox(height: 6),
                Row(
                  children: [
                    for (final (minute, align) in [
                      (from, TextAlign.left),
                      ((from + to) ~/ 2, TextAlign.center),
                      (to % 1440, TextAlign.right),
                    ])
                      Expanded(
                        child: Text(
                          LabTime.clock(minute),
                          textAlign: align,
                          maxLines: 1,
                          overflow: TextOverflow.fade,
                          softWrap: false,
                          style: AppTheme.label(context),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 16,
                  runSpacing: 6,
                  children: [
                    _Key(color: theme.colorScheme.primary, text: 'Someone in'),
                    _Key(color: AppTheme.raised(context), text: 'Empty'),
                    _Key(
                      color: AppTheme.line(context),
                      text: 'No record',
                      outlined: true,
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      ],
    );
  }
}

/// Lab minute of the day -> someone was in, from the minute records.
Map<int, bool> occupancyMinutes(List<DeviceReading> records) => {
  for (final r in records)
    LabTime.minuteOf(LabTime.wall(r.recordedAt)): r.radarPresent || r.pirMotion,
};

class _Timeline extends StatelessWidget {
  const _Timeline({
    required this.minutes,
    required this.from,
    required this.to,
    required this.now,
  });

  final Map<int, bool> minutes;
  final int from, to, now;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: 28,
      child: CustomPaint(
        size: Size.infinite,
        painter: _TimelinePainter(
          minutes: minutes,
          from: from,
          to: to,
          now: now,
          on: scheme.primary,
          off: AppTheme.raised(context),
          none: AppTheme.line(context),
        ),
      ),
    );
  }
}

class _TimelinePainter extends CustomPainter {
  _TimelinePainter({
    required this.minutes,
    required this.from,
    required this.to,
    required this.now,
    required this.on,
    required this.off,
    required this.none,
  });

  final Map<int, bool> minutes;
  final int from, to, now;
  final Color on, off, none;

  @override
  void paint(Canvas canvas, Size size) {
    final span = (to - from).toDouble();
    final rect = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(6),
    );
    canvas.save();
    canvas.clipRRect(rect);
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = none.withValues(alpha: 0.35),
    );
    final width = size.width / span;
    for (var m = from; m < to; m++) {
      final state = minutes[m];
      if (state == null) continue;
      canvas.drawRect(
        Rect.fromLTWH((m - from) * width, 0, width + 0.6, size.height),
        Paint()..color = state ? on : off,
      );
    }
    if (now > from && now < to) {
      final x = (now - from) * width;
      canvas.drawRect(
        Rect.fromLTWH(x - 1, 0, 2, size.height),
        Paint()..color = const Color(0xFFE0533D),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_TimelinePainter old) =>
      old.minutes != minutes || old.now != now || old.on != on;
}

class _Key extends StatelessWidget {
  const _Key({required this.color, required this.text, this.outlined = false});

  final Color color;
  final String text;
  final bool outlined;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 14,
          height: 14,
          decoration: BoxDecoration(
            color: outlined ? color.withValues(alpha: 0.35) : color,
            borderRadius: BorderRadius.circular(3),
          ),
        ),
        const SizedBox(width: 6),
        Text(text, style: AppTheme.label(context)),
      ],
    );
  }
}

/// A photo the board kept, with what it is about.
class _KeptCard extends StatelessWidget {
  const _KeptCard({
    required this.title,
    required this.icon,
    required this.kept,
    required this.empty,
    required this.lines,
    required this.onOpen,
    required this.openLabel,
  });

  final String title;
  final IconData icon;
  final KeptPhoto? kept;
  final String empty;
  final List<String> lines;
  final VoidCallback? onOpen;
  final String openLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final lab = LabScope.of(context);
    final kept = this.kept;
    final at = kept?.takenAt;
    return SectionCard(
      title: title,
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
      children: [
        if (kept == null)
          Row(
            children: [
              Icon(icon, color: AppTheme.muted(context)),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  empty,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: AppTheme.muted(context),
                  ),
                ),
              ),
            ],
          )
        else
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              GestureDetector(
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    fullscreenDialog: true,
                    builder: (_) => _FullView(fixed: kept.bytes),
                  ),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
                  child: SizedBox(
                    width: 120,
                    height: 90,
                    child: ColoredBox(
                      color: const Color(0xFF13171D),
                      child: Image.memory(
                        kept.bytes,
                        fit: BoxFit.cover,
                        gaplessPlayback: true,
                        semanticLabel: title,
                        errorBuilder: (_, _, _) => const Icon(
                          Icons.broken_image_outlined,
                          color: Colors.white70,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      [
                        at == null
                            ? 'Time unknown'
                            : LabTime.stamp(at, lab.now),
                        if (kept.demo) 'Demo',
                      ].join(' · '),
                      style: theme.textTheme.titleSmall,
                    ),
                    for (final line in lines)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(line, style: theme.textTheme.bodyMedium),
                      ),
                    if (onOpen != null)
                      TextButton(
                        style: TextButton.styleFrom(
                          padding: EdgeInsets.zero,
                          alignment: Alignment.centerLeft,
                        ),
                        onPressed: onOpen,
                        child: Text(openLabel),
                      ),
                  ],
                ),
              ),
            ],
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
    final l = status?.lightLux;
    final normal = [
      if (t != null) '${t.toStringAsFixed(1)} °C',
      if (h != null) '${h.toStringAsFixed(0)}%',
      if (l != null) '${l.round()} lx',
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
