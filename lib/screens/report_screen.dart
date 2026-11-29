import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../data/day_stats_store.dart';
import '../data/reading_history.dart';
import '../logic/lab_time.dart';
import '../logic/report.dart';
import '../models/lab_models.dart';
import '../state/lab_state.dart';
import '../theme/app_theme.dart';
import '../widgets/ui_kit.dart';

/// The lab over an hour, a day, a week, a month or a year, next to the one
/// before: big numbers, "hours in use" side by side, a ring and bars. The
/// slide view is 16:9 and saves as a picture for a presentation.
class ReportScreen extends StatefulWidget {
  const ReportScreen({super.key, this.preview});

  /// A fixed report, for tests.
  final ReportData? preview;

  @override
  State<ReportScreen> createState() => _ReportScreenState();
}

class _ReportScreenState extends State<ReportScreen> {
  ReportPeriod _period = ReportPeriod.week;
  DateTime? _anchor;
  Future<ReportData>? _data;

  DateTime _today(LabState lab) => LabTime.day(lab.labNow);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _data ??= _load();
  }

  Future<ReportData> _load() async {
    final preview = widget.preview;
    if (preview != null) return preview;
    final lab = LabScope.of(context);
    final today = _today(lab);
    final anchor = _anchor ?? today;
    if (_period.fromReadings) {
      final lights = {
        for (final d in lab.devices)
          if (d.kind == DeviceKind.light) d.slot,
      };
      final cooling = {
        for (final d in lab.devices)
          if (d.kind == DeviceKind.cooling) d.slot,
      };
      if (_period == ReportPeriod.hour) {
        final now = DateTime.now();
        final hourAgo = now.subtract(const Duration(hours: 1));
        final cur = await loadReadings(since: hourAgo);
        final prev = await loadReadings(
          since: hourAgo.subtract(const Duration(hours: 1)),
          until: hourAgo,
        );
        return reportFromReadings(
          _period,
          periodTitle(_period, anchor),
          [
            for (final r in cur)
              if (!r.demo) r,
          ],
          [
            for (final r in prev)
              if (!r.demo) r,
          ],
          lightSlots: lights,
          coolingSlots: cooling,
          spanMinutes: 60,
        );
      }
      final start = LabTime.moment(LabTime.key(anchor), 0);
      final prevStart = start.subtract(const Duration(days: 1));
      final cur = await loadReadings(
        since: start,
        until: start.add(const Duration(days: 1)),
      );
      final prev = await loadReadings(since: prevStart, until: start);
      final span = anchor == today ? LabTime.minuteOf(lab.labNow) + 1 : 1440;
      return reportFromReadings(
        _period,
        periodTitle(_period, anchor),
        [
          for (final r in cur)
            if (!r.demo) r,
        ],
        [
          for (final r in prev)
            if (!r.demo) r,
        ],
        lightSlots: lights,
        coolingSlots: cooling,
        spanMinutes: span,
      );
    }
    final (start, end) = periodDays(_period, anchor);
    final (prevStart, prevEnd) = periodDays(
      _period,
      previousPeriod(_period, anchor),
    );
    final now = await loadDayStats(LabTime.key(start), LabTime.key(end));
    final before = await loadDayStats(
      LabTime.key(prevStart),
      LabTime.key(prevEnd),
    );
    return reportFromDays(_period, anchor, now, before, today);
  }

  void _reload() => setState(() => _data = _load());

  void _step(int direction) {
    final lab = LabScope.of(context);
    final anchor = _anchor ?? _today(lab);
    final next = switch (_period) {
      ReportPeriod.week => anchor.add(Duration(days: 7 * direction)),
      ReportPeriod.month => DateTime.utc(anchor.year, anchor.month + direction),
      ReportPeriod.year => DateTime.utc(anchor.year + direction),
      _ => anchor.add(Duration(days: direction)),
    };
    if (next.isAfter(_today(lab))) return;
    _anchor = next;
    _reload();
  }

  void _openSlide(ReportData data) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => _SlideView(data: data),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Report')),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
          children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SegmentedButton<ReportPeriod>(
                segments: [
                  for (final p in ReportPeriod.values)
                    ButtonSegment(value: p, label: Text(p.label)),
                ],
                selected: {_period},
                showSelectedIcon: false,
                onSelectionChanged: (s) {
                  _period = s.first;
                  _anchor = null;
                  _reload();
                },
              ),
            ),
            if (_period != ReportPeriod.hour)
              Row(
                children: [
                  IconButton(
                    tooltip: 'Earlier',
                    onPressed: () => _step(-1),
                    icon: const Icon(Icons.chevron_left),
                  ),
                  const Spacer(),
                  IconButton(
                    tooltip: 'Later',
                    onPressed: () => _step(1),
                    icon: const Icon(Icons.chevron_right),
                  ),
                ],
              ),
            const SizedBox(height: 4),
            FutureBuilder<ReportData>(
              future: _data,
              builder: (context, snap) {
                if (snap.connectionState != ConnectionState.done) {
                  return const Padding(
                    padding: EdgeInsets.all(40),
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                final data = snap.data;
                if (data == null) {
                  return const Padding(
                    padding: EdgeInsets.all(24),
                    child: Text('The report could not be loaded.'),
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ReportBody(data: data),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: () => _openSlide(data),
                      icon: const Icon(Icons.slideshow_outlined),
                      label: const Text('Slide view and save picture'),
                    ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

const _now = Color(0xFF3B33D9);
const _before = Color(0xFFD5DBFB);
const _teal = Color(0xFF2BD9C2);
const _rose = Color(0xFFF2707A);

/// The report itself; side by side when wide (the slide), stacked on a phone.
class ReportBody extends StatelessWidget {
  const ReportBody({super.key, required this.data, this.wide = false});

  final ReportData data;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final n = data.now, b = data.before;
    String hours(int minutes) => minutes < 60
        ? '$minutes min'
        : '${(minutes / 60).toStringAsFixed(1)} h';

    final kpis = [
      _Kpi(
        icon: Icons.groups_outlined,
        value: hours(n.occupied),
        label: 'Room in use',
        change: ReportData.change(n.occupied, b.occupied),
      ),
      _Kpi(
        icon: Icons.thermostat,
        value: n.avgTemp == null ? '--' : '${n.avgTemp!.toStringAsFixed(1)} °C',
        label: n.maxTemp == null
            ? 'Average temperature'
            : 'Average, highest ${n.maxTemp!.toStringAsFixed(1)} °C',
        change: n.avgTemp == null || b.avgTemp == null
            ? null
            : ReportData.change(n.avgTemp!, b.avgTemp!),
        goodWhenDown: true,
      ),
      _Kpi(
        icon: Icons.local_fire_department_outlined,
        value: '${n.alarms}',
        label: 'Alarms',
        change: ReportData.change(n.alarms, b.alarms),
        goodWhenDown: true,
      ),
    ];

    final span = math.max(data.spanMinutes, 1);
    final inUse = n.occupied / span;
    final empty = (n.boardMinutes - n.occupied).clamp(0, span) / span;
    final ring = _RingPanel(
      inUse: inUse,
      empty: empty,
      bars: [
        ('Board online', n.boardMinutes / span, _now),
        ('Lights on', n.lights / span, _teal),
        ('Cooling on', n.cooling / span, _rose),
      ],
    );

    final left = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          data.title,
          style: theme.textTheme.headlineSmall?.copyWith(
            color: _now,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 14),
        Wrap(spacing: 10, runSpacing: 10, children: kpis),
        const SizedBox(height: 18),
        Text(
          'Room in use (${data.unit}): this ${data.period.noun} and the one before',
          style: theme.textTheme.titleSmall,
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 180,
          child: _CompareBars(
            labels: data.labels,
            current: data.current,
            previous: data.previous,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 16,
          children: [
            _Dot(color: _now, text: 'This ${data.period.noun}'),
            _Dot(color: _before, text: 'The one before'),
          ],
        ),
      ],
    );

    if (wide) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(flex: 3, child: left),
          const SizedBox(width: 28),
          Expanded(flex: 2, child: ring),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [left, const SizedBox(height: 20), ring],
    );
  }
}

class _Kpi extends StatelessWidget {
  const _Kpi({
    required this.icon,
    required this.value,
    required this.label,
    required this.change,
    this.goodWhenDown = false,
  });

  final IconData icon;
  final String value, label;
  final int? change;
  final bool goodWhenDown;

  @override
  Widget build(BuildContext context) {
    final c = change;
    final up = (c ?? 0) > 0;
    final good = c == null || c == 0 || (up != goodWhenDown);
    return Container(
      width: 150,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.line(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: _teal, size: 26),
          const SizedBox(height: 6),
          Text(
            value,
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: _now,
            ),
          ),
          Text(label, style: AppTheme.label(context)),
          if (c != null)
            Text(
              '${up
                  ? '▲'
                  : c < 0
                  ? '▼'
                  : '='} ${c.abs()}%',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: good ? const Color(0xFF1B8A5A) : const Color(0xFFC0392B),
              ),
            ),
        ],
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot({required this.color, required this.text});

  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 12,
        height: 12,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
      const SizedBox(width: 6),
      Text(text, style: AppTheme.label(context)),
    ],
  );
}

/// Two bars per bucket: now and before.
class _CompareBars extends StatelessWidget {
  const _CompareBars({
    required this.labels,
    required this.current,
    required this.previous,
  });

  final List<String> labels;
  final List<double> current, previous;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.infinite,
      painter: _BarsPainter(
        labels: labels,
        current: current,
        previous: previous,
        line: AppTheme.line(context),
        text: AppTheme.muted(context),
      ),
    );
  }
}

class _BarsPainter extends CustomPainter {
  _BarsPainter({
    required this.labels,
    required this.current,
    required this.previous,
    required this.line,
    required this.text,
  });

  final List<String> labels;
  final List<double> current, previous;
  final Color line, text;

  @override
  void paint(Canvas canvas, Size size) {
    const labelRow = 20.0, axis = 30.0;
    final plot = Rect.fromLTWH(
      axis,
      4,
      size.width - axis,
      size.height - labelRow - 4,
    );
    final top = [...current, ...previous, 0.001].reduce(math.max);
    final nice = top <= 1 ? 1.0 : (top <= 5 ? 5.0 : (top / 5).ceil() * 5.0);
    void label(String s, Offset at, {TextAlign align = TextAlign.center}) {
      final p = TextPainter(
        text: TextSpan(
          text: s,
          style: TextStyle(color: text, fontSize: 11),
        ),
        textDirection: TextDirection.ltr,
        textAlign: align,
      )..layout(maxWidth: 40);
      p.paint(
        canvas,
        at - Offset(align == TextAlign.right ? p.width : p.width / 2, 0),
      );
    }

    for (var i = 0; i <= 4; i++) {
      final y = plot.bottom - plot.height * i / 4;
      canvas.drawLine(
        Offset(plot.left, y),
        Offset(plot.right, y),
        Paint()..color = line,
      );
      final v = nice * i / 4;
      label(
        v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(1),
        Offset(axis - 4, y - 7),
        align: TextAlign.right,
      );
    }
    final n = labels.length;
    final group = plot.width / n;
    final bar = math.min(group * 0.32, 22.0);
    final every = n > 14 ? 3 : (n > 8 ? 2 : 1);
    for (var i = 0; i < n; i++) {
      final cx = plot.left + group * i + group / 2;
      for (final (j, values, color) in [
        (0, previous, _before),
        (1, current, _now),
      ]) {
        final v = i < values.length ? values[i] : 0.0;
        final h = plot.height * (v / nice).clamp(0.0, 1.0);
        final x = cx + (j == 0 ? -bar - 1 : 1);
        canvas.drawRRect(
          RRect.fromRectAndCorners(
            Rect.fromLTWH(x, plot.bottom - h, bar, h),
            topLeft: const Radius.circular(3),
            topRight: const Radius.circular(3),
          ),
          Paint()..color = color,
        );
      }
      if (i % every == 0) label(labels[i], Offset(cx, plot.bottom + 4));
    }
  }

  @override
  bool shouldRepaint(_BarsPainter old) =>
      old.current != current || old.previous != previous;
}

/// The ring (share of the time the room was in use) and three bars.
class _RingPanel extends StatelessWidget {
  const _RingPanel({
    required this.inUse,
    required this.empty,
    required this.bars,
  });

  final double inUse, empty;
  final List<(String, double, Color)> bars;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppTheme.line(context), width: 2),
      ),
      child: Column(
        children: [
          SizedBox(
            width: 170,
            height: 170,
            child: CustomPaint(
              painter: _RingPainter(
                parts: [(inUse, _now), (empty, _teal)],
                rest: AppTheme.raised(context),
              ),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '${(inUse * 100).round()}%',
                      style: const TextStyle(
                        fontSize: 32,
                        fontWeight: FontWeight.w800,
                        color: _now,
                      ),
                    ),
                    Text(
                      'of the time\nin use',
                      textAlign: TextAlign.center,
                      style: AppTheme.label(context),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 14,
            children: const [
              _Dot(color: _now, text: 'In use'),
              _Dot(color: _teal, text: 'Empty'),
            ],
          ),
          const SizedBox(height: 14),
          for (final (label, share, color) in bars) ...[
            Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: color,
                      fontStyle: FontStyle.italic,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Text('${(share * 100).clamp(0, 100).round()}%'),
              ],
            ),
            const SizedBox(height: 4),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: share.clamp(0.0, 1.0),
                minHeight: 12,
                color: color,
                backgroundColor: AppTheme.raised(context),
              ),
            ),
            const SizedBox(height: 10),
          ],
        ],
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({required this.parts, required this.rest});

  final List<(double, Color)> parts;
  final Color rest;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 26.0;
    final rect = (Offset.zero & size).deflate(stroke / 2);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    canvas.drawArc(rect, 0, math.pi * 2, false, paint..color = rest);
    var start = -math.pi / 2;
    for (final (share, color) in parts) {
      final sweep = math.pi * 2 * share.clamp(0.0, 1.0);
      if (sweep <= 0) continue;
      canvas.drawArc(rect, start, sweep, false, paint..color = color);
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.parts != parts;
}

/// The report as a 16:9 slide, sideways, with a button to save it.
class _SlideView extends StatefulWidget {
  const _SlideView({required this.data});

  final ReportData data;

  @override
  State<_SlideView> createState() => _SlideViewState();
}

class _SlideViewState extends State<_SlideView> {
  final _slide = GlobalKey();

  @override
  void initState() {
    super.initState();
    SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
  }

  @override
  void dispose() {
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    super.dispose();
  }

  Future<void> _save() async {
    final messenger = ScaffoldMessenger.of(context);
    final boundary =
        _slide.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null) return;
    final image = await boundary.toImage(pixelRatio: 1.5);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    if (png == null) return;
    try {
      await FilePicker.saveFile(
        dialogTitle: 'Save slide',
        fileName: 'lab-report-${widget.data.period.name}.png',
        bytes: Uint8List.view(png.buffer),
        mimeType: 'image/png',
      );
    } catch (error) {
      debugPrint('Slide not saved: $error');
      showMessage(messenger, 'Could not save the picture.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF1E1E2A),
      body: SafeArea(
        child: Stack(
          children: [
            Center(
              child: FittedBox(
                child: RepaintBoundary(
                  key: _slide,
                  child: Container(
                    width: 1280,
                    height: 720,
                    color: Colors.white,
                    child: Stack(
                      children: [
                        // Corner shapes, as on a template slide.
                        Positioned(
                          right: 0,
                          top: 0,
                          child: Container(
                            width: 230,
                            height: 280,
                            color: _now,
                          ),
                        ),
                        Positioned(
                          left: 0,
                          bottom: 0,
                          child: Container(
                            width: 110,
                            height: 80,
                            color: _teal,
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(90, 60, 70, 60),
                          child: Theme(
                            data: AppTheme.light(),
                            child: ReportBody(data: widget.data, wide: true),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              right: 12,
              top: 8,
              child: Row(
                children: [
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 44),
                    ),
                    onPressed: _save,
                    icon: const Icon(Icons.download_outlined),
                    label: const Text('Save picture'),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
