import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/day_stats_store.dart';
import '../data/reading_history.dart';
import '../logic/lab_time.dart';
import '../logic/report.dart';
import '../models/device_reading.dart';
import '../models/lab_models.dart';
import '../state/lab_state.dart';
import '../theme/app_theme.dart';
import '../widgets/action_feedback.dart';
import '../widgets/bar_chart.dart';
import '../widgets/file_actions.dart';
import '../widgets/sideways_page.dart';
import '../widgets/ui_kit.dart';
import 'readings_section.dart';

/// The lab over a day, a week, a month or a year, next to the one before:
/// four numbers, then "room in use" side by side with the period before and
/// the temperature. A day also shows every reading the board kept (once the
/// History page). The slide view is 16:9 and saves as a picture.
class ReportScreen extends StatefulWidget {
  const ReportScreen({super.key, this.preview, this.previewReadings});

  /// A fixed report, for tests.
  final ReportData? preview;

  /// The day's minute records to go with [preview].
  final List<DeviceReading>? previewReadings;

  /// Where the numbers come from: the database, or example data in the
  /// local preview.
  static Future<List<DayStat>> Function(String from, String until) loadDays =
      loadDayStats;
  static Future<List<DeviceReading>> Function({
    required DateTime since,
    DateTime? until,
  })
  loadMinutes = loadReadings;

  @override
  State<ReportScreen> createState() => _ReportScreenState();
}

typedef _Loaded = ({ReportData report, List<DeviceReading> readings});

class _ReportScreenState extends State<ReportScreen> {
  late ReportPeriod _period = widget.preview?.period ?? ReportPeriod.week;

  /// The day chosen (lab date); null: today.
  DateTime? _anchor;

  Future<_Loaded>? _data;

  DateTime _today(LabState lab) => LabTime.day(lab.labNow);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _data ??= _load();
  }

  Future<_Loaded> _load() async {
    final preview = widget.preview;
    if (preview != null) {
      return (report: preview, readings: widget.previewReadings ?? const []);
    }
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
      final start = LabTime.moment(LabTime.key(anchor), 0);
      final prevStart = start.subtract(const Duration(days: 1));
      final all = await ReportScreen.loadMinutes(
        since: start,
        until: start.add(const Duration(days: 1)),
      );
      final cur = [
        for (final r in all)
          if (!r.demo) r,
      ];
      final prev = await ReportScreen.loadMinutes(
        since: prevStart,
        until: start,
      );
      final span = anchor == today ? LabTime.minuteOf(lab.labNow) + 1 : 1440;
      final (nowName, beforeName) = periodNames(_period, anchor);
      final report = reportFromReadings(
        _period,
        periodTitle(_period, anchor),
        nowName: nowName,
        beforeName: beforeName,
        cur,
        [
          for (final r in prev)
            if (!r.demo) r,
        ],
        lightSlots: lights,
        coolingSlots: cooling,
        spanMinutes: span,
      );
      return (report: report, readings: all);
    }
    final (start, end) = periodDays(_period, anchor);
    final (prevStart, prevEnd) = periodDays(
      _period,
      previousPeriod(_period, anchor),
    );
    final now = await ReportScreen.loadDays(
      LabTime.key(start),
      LabTime.key(end),
    );
    final before = await ReportScreen.loadDays(
      LabTime.key(prevStart),
      LabTime.key(prevEnd),
    );
    return (
      report: reportFromDays(_period, anchor, now, before, today),
      readings: const <DeviceReading>[],
    );
  }

  /// One day of the week chosen: its report, with every reading.
  void _openDay(int index) {
    final lab = LabScope.of(context);
    final (first, _) = periodDays(_period, _anchor ?? _today(lab));
    final day = first.add(Duration(days: index));
    if (day.isAfter(_today(lab))) return;
    _period = ReportPeriod.day;
    _anchor = day;
    _reload();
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

  /// Any day for the report.
  Future<void> _pickDate() async {
    final lab = LabScope.of(context);
    final today = _today(lab);
    final current = _anchor ?? today;
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime(current.year, current.month, current.day),
      firstDate: DateTime(today.year - 2),
      lastDate: DateTime(today.year, today.month, today.day),
      helpText: 'Report for',
    );
    if (picked == null || !mounted) return;
    final day = DateTime.utc(picked.year, picked.month, picked.day);
    _anchor = day;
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
      appBar: AppBar(
        title: const Text('Report'),
        actions: [
          IconButton(
            onPressed: _reload,
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
          children: [
            // Every period fits across, so none is cut off.
            Row(
              children: [
                for (final p in ReportPeriod.values)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: PillTab(
                        label: p.label,
                        color: _now,
                        ink: Colors.white,
                        chosen: p == _period,
                        onTap: () {
                          _period = p;
                          _anchor = null;
                          _reload();
                        },
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                IconButton(
                  tooltip: 'Earlier',
                  onPressed: () => _step(-1),
                  icon: const Icon(Icons.chevron_left),
                ),
                Expanded(
                  child: TextButton.icon(
                    onPressed: _pickDate,
                    icon: const Icon(Icons.calendar_month_outlined),
                    label: const Text('Pick a date'),
                  ),
                ),
                IconButton(
                  tooltip: 'Later',
                  onPressed: () => _step(1),
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
            const SizedBox(height: 4),
            FutureBuilder<_Loaded>(
              future: _data,
              builder: (context, snap) {
                if (snap.connectionState != ConnectionState.done) {
                  return const Padding(
                    padding: EdgeInsets.all(40),
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                final loaded = snap.data;
                if (loaded == null) {
                  return const Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'The report could not be loaded. Check the '
                      'connection and tap refresh.',
                    ),
                  );
                }
                final data = loaded.report;
                final lab = LabScope.of(context);
                final day = _anchor ?? _today(lab);
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ReportBody(
                      data: data,
                      onPickBucket: _period == ReportPeriod.week
                          ? _openDay
                          : null,
                    ),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: () => _openSlide(data),
                      icon: const Icon(Icons.slideshow_outlined),
                      label: const Text('Slide view and save picture'),
                    ),
                    if (_period == ReportPeriod.day) ...[
                      const SizedBox(height: 28),
                      ReadingsSection(readings: loaded.readings, day: day),
                    ],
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

/// Whole percent of a share, 0 to 100.
String _pct(double share) => '${(share * 100).clamp(0, 100).round()}%';

/// A white box with a thin line round it: the numbers and the charts.
BoxDecoration _boxLook(BuildContext context) => BoxDecoration(
  color: Theme.of(context).colorScheme.surface,
  borderRadius: BorderRadius.circular(14),
  border: Border.all(color: AppTheme.line(context)),
);

/// The report itself: four numbers, then two charts. On the slide the
/// numbers are in one row and the charts side by side; on a phone the
/// numbers are two by two and the charts one under the other.
class ReportBody extends StatelessWidget {
  const ReportBody({
    super.key,
    required this.data,
    this.wide = false,
    this.onPickBucket,
  });

  final ReportData data;
  final bool wide;

  /// Tapping a temperature bar (a day of the week) opens that day.
  final ValueChanged<int>? onPickBucket;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final n = data.now, b = data.before;
    final span = math.max(data.spanMinutes, 1);
    String hours(int minutes) => minutes < 60
        ? '$minutes min'
        : '${(minutes / 60).toStringAsFixed(1)} h';

    final kpis = [
      _Kpi(
        icon: Icons.groups_outlined,
        label: 'Room in use',
        value: hours(n.occupied),
        note: '${_pct(n.occupied / span)} of the time',
        change: ReportData.change(n.occupied, b.occupied),
      ),
      _Kpi(
        icon: Icons.thermostat,
        label: 'Avg temp',
        value: n.avgTemp == null ? '--' : '${n.avgTemp!.toStringAsFixed(1)} °C',
        change: n.avgTemp == null || b.avgTemp == null
            ? null
            : ReportData.change(n.avgTemp!, b.avgTemp!),
        goodWhenDown: true,
      ),
      _Kpi(
        icon: Icons.local_fire_department_outlined,
        label: 'Alarms',
        value: '${n.alarms}',
        change: ReportData.change(n.alarms, b.alarms),
        goodWhenDown: true,
      ),
      _Kpi(
        icon: Icons.lightbulb_outline,
        label: 'Lights on',
        value: _pct(n.lights / span),
        note: 'Cooling on ${_pct(n.cooling / span)}',
      ),
    ];

    // Cards in a row, all as tall as the tallest.
    Widget row(List<Widget> cards) => IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, k) in cards.indexed) ...[
            if (i > 0) const SizedBox(width: 10),
            Expanded(child: k),
          ],
        ],
      ),
    );
    final numbers = wide
        ? row(kpis)
        : Column(
            children: [
              row(kpis.sublist(0, 2)),
              const SizedBox(height: 10),
              row(kpis.sublist(2)),
            ],
          );

    final use = _Panel(
      title: data.unit == 'min' ? 'Minutes in use' : 'Hours in use',
      subtitle: data.busiest == null
          ? null
          : Text(data.busiest!, style: AppTheme.label(context)),
      children: [
        SizedBox(
          height: wide ? 190 : 214,
          child: _CompareBars(
            labels: data.labels,
            current: data.current,
            previous: data.previous,
            unit: data.unit,
            nowName: data.nowName,
            beforeName: data.beforeName,
            still: wide,
          ),
        ),
        const SizedBox(height: 6),
        _Legend(
          still: wide,
          title: 'What the bars mean',
          items: [
            (
              _now,
              data.nowName,
              '${data.barMeaning} Dark blue is the period you chose.',
            ),
            (
              _before,
              data.beforeName,
              'The period just before it, in light blue beside each dark '
                  'bar, so you can compare. No light bar means nobody was in '
                  'the room then.',
            ),
          ],
        ),
      ],
    );
    // A day's temperature is in "Every reading" below it on the phone.
    final temperature = wide || data.period != ReportPeriod.day
        ? _TempChart(data: data, still: wide, onPick: onPickBucket)
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          data.title,
          style: theme.textTheme.headlineSmall?.copyWith(
            color: _now,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          'Compared with ${data.beforeName} · board online '
          '${_pct(n.boardMinutes / span)} of the time',
          style: AppTheme.label(context),
        ),
        const SizedBox(height: 14),
        numbers,
        const SizedBox(height: 16),
        if (wide)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: use),
              const SizedBox(width: 16),
              Expanded(child: temperature!),
            ],
          )
        else ...[
          use,
          if (temperature != null) ...[const SizedBox(height: 16), temperature],
        ],
      ],
    );
  }
}

/// One number: what it is, the number, and how it moved since before.
class _Kpi extends StatelessWidget {
  const _Kpi({
    required this.icon,
    required this.label,
    required this.value,
    this.note,
    this.change,
    this.goodWhenDown = false,
  });

  final IconData icon;
  final String label, value;
  final String? note;
  final int? change;
  final bool goodWhenDown;

  @override
  Widget build(BuildContext context) {
    final c = change;
    final good = c == null || c == 0 || ((c > 0) != goodWhenDown);
    final tone = good ? const Color(0xFF1B8A5A) : const Color(0xFFC0392B);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: _boxLook(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: _teal, size: 18),
              const SizedBox(width: 6),
              Expanded(child: Text(label, style: AppTheme.label(context))),
            ],
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: const TextStyle(
                fontSize: 26,
                fontWeight: FontWeight.w800,
                color: _now,
              ),
            ),
          ),
          if (c != null || note != null) ...[
            const SizedBox(height: 2),
            Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (c != null)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        c > 0
                            ? Icons.arrow_upward
                            : c < 0
                            ? Icons.arrow_downward
                            : Icons.remove,
                        size: 14,
                        color: tone,
                        semanticLabel: c > 0
                            ? 'up'
                            : c < 0
                            ? 'down'
                            : 'same',
                      ),
                      Text(
                        '${c.abs()}%',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: tone,
                        ),
                      ),
                    ],
                  ),
                if (note case final text?)
                  Text(text, style: AppTheme.label(context)),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// A chart in a box: its name, one line about it, then the chart.
class _Panel extends StatelessWidget {
  const _Panel({required this.title, this.subtitle, required this.children});

  final String title;
  final Widget? subtitle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
      decoration: _boxLook(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: Theme.of(context).textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.w800),
          ),
          if (subtitle case final line?) ...[const SizedBox(height: 2), line],
          const SizedBox(height: 12),
          ...children,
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
      Flexible(child: Text(text, style: AppTheme.label(context))),
    ],
  );
}

/// Two bars per bucket: now and before. Tapping a pair shows its numbers.
class _CompareBars extends StatefulWidget {
  const _CompareBars({
    required this.labels,
    required this.current,
    required this.previous,
    required this.unit,
    required this.nowName,
    required this.beforeName,
    this.still = false,
  });

  final List<String> labels;
  final List<double> current, previous;

  /// On the slide (a picture): nothing to tap, so no "Tap a bar" line.
  final bool still;

  /// "min" or "h", written above the side numbers.
  final String unit;
  final String nowName, beforeName;

  @override
  State<_CompareBars> createState() => _CompareBarsState();
}

class _CompareBarsState extends State<_CompareBars> {
  int? _picked;

  String _amount(List<double> values, int i) {
    final v = i < values.length ? values[i] : 0.0;
    if (widget.unit == 'min' || v < 1) {
      final minutes = widget.unit == 'min' ? v : v * 60;
      return '${minutes.round()} min';
    }
    return '${v.toStringAsFixed(1)} h';
  }

  @override
  Widget build(BuildContext context) {
    final picked = _picked;
    final n = widget.labels.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!widget.still) ...[
          Container(
            height: 34,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            alignment: Alignment.centerLeft,
            decoration: BoxDecoration(
              color: AppTheme.raised(context),
              borderRadius: BorderRadius.circular(8),
            ),
            child: picked == null
                ? Text(
                    'Tap a bar to see its numbers',
                    style: AppTheme.label(context),
                  )
                : FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: '${widget.labels[picked]}   ',
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          TextSpan(
                            text: _amount(widget.current, picked),
                            style: const TextStyle(
                              color: _now,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const TextSpan(text: ' now   '),
                          TextSpan(
                            text: _amount(widget.previous, picked),
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          const TextSpan(text: ' before'),
                        ],
                      ),
                    ),
                  ),
          ),
          const SizedBox(height: 6),
        ],
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) => GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (d) {
                const axis = 30.0;
                if (n == 0 || d.localPosition.dx < axis) return;
                final i =
                    ((d.localPosition.dx - axis) / ((box.maxWidth - axis) / n))
                        .floor()
                        .clamp(0, n - 1);
                setState(() => _picked = _picked == i ? null : i);
              },
              child: CustomPaint(
                size: Size.infinite,
                painter: _BarsPainter(
                  labels: widget.labels,
                  current: widget.current,
                  previous: widget.previous,
                  unit: widget.unit,
                  picked: picked,
                  line: AppTheme.line(context),
                  text: AppTheme.muted(context),
                  band: _now.withValues(alpha: 0.07),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Coloured dots that say what each colour is; tapping one explains them all.
class _Legend extends StatelessWidget {
  const _Legend({required this.title, required this.items, this.still = false});

  final String title;

  /// On the slide: the colours only, no link to tap.
  final bool still;

  /// Colour, name, what it means.
  final List<(Color, String, String)> items;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => _explain(context, title, items),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Wrap(
          spacing: 14,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final (color, name, _) in items)
              _Dot(color: color, text: name),
            // Wraps rather than overflowing when the text is large.
            if (!still)
              const Text.rich(
                TextSpan(
                  children: [
                    WidgetSpan(
                      alignment: PlaceholderAlignment.middle,
                      child: Padding(
                        padding: EdgeInsets.only(right: 4),
                        child: Icon(Icons.info_outline, size: 16, color: _now),
                      ),
                    ),
                    TextSpan(
                      text: 'What do the colours mean?',
                      style: TextStyle(
                        color: _now,
                        fontWeight: FontWeight.w700,
                        decoration: TextDecoration.underline,
                        decorationColor: _now,
                      ),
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

/// A sheet listing each colour and what it means.
void _explain(
  BuildContext context,
  String title,
  List<(Color, String, String)> items,
) {
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheetContext) => SheetBody(
      title: title,
      children: [
        for (final (color, name, meaning) in items)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 22,
                  height: 22,
                  margin: const EdgeInsets.only(top: 2),
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: AppTheme.line(sheetContext)),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 16,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(meaning),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    ),
  );
}

class _BarsPainter extends CustomPainter {
  _BarsPainter({
    required this.labels,
    required this.current,
    required this.previous,
    required this.unit,
    required this.line,
    required this.text,
    required this.band,
    this.picked,
  });

  final List<String> labels;
  final List<double> current, previous;
  final String unit;
  final Color line, text, band;
  final int? picked;

  @override
  void paint(Canvas canvas, Size size) {
    const labelRow = 20.0, axis = 30.0, unitRow = 16.0;
    final plot = Rect.fromLTWH(
      axis,
      unitRow + 4,
      size.width - axis,
      size.height - labelRow - unitRow - 4,
    );
    final top = [...current, ...previous, 0.001].reduce(math.max);
    final step = niceStep(top);
    final nice = step * 4;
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

    // The unit in words, above the numbers on the side.
    final unitText = TextPainter(
      text: TextSpan(
        text: unit == 'min' ? 'minutes' : 'hours',
        style: TextStyle(color: text, fontSize: 11),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    unitText.paint(canvas, Offset.zero);
    for (var i = 0; i <= 4; i++) {
      final y = plot.bottom - plot.height * i / 4;
      canvas.drawLine(
        Offset(plot.left, y),
        Offset(plot.right, y),
        Paint()..color = line,
      );
      final v = step * i;
      label(
        v == v.roundToDouble()
            ? '${v.round()}'
            : v
                  .toStringAsFixed(step < 0.1 ? 2 : (step < 1 ? 2 : 1))
                  .replaceFirst(RegExp(r'0+$'), ''),
        Offset(axis - 4, y - 7),
        align: TextAlign.right,
      );
    }
    final n = labels.length;
    final group = plot.width / n;
    final bar = math.min(group * 0.32, 22.0);
    final every = n > 14 ? 3 : (n > 8 ? 2 : 1);
    if (picked case final p? when p < n) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(plot.left + group * p, plot.top, group, plot.height),
          const Radius.circular(6),
        ),
        Paint()..color = band,
      );
    }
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
      old.current != current ||
      old.previous != previous ||
      old.picked != picked;
}

/// The temperature over the period: the average of each day (or hour,
/// week, month), the hottest bar in rose.
class _TempChart extends StatelessWidget {
  const _TempChart({required this.data, this.still = false, this.onPick});

  final ReportData data;

  /// On the slide: nothing to tap.
  final bool still;
  final ValueChanged<int>? onPick;

  @override
  Widget build(BuildContext context) {
    final all = data.temps;
    final known = [for (final t in all) ?t];
    final top = known.isEmpty ? null : known.reduce(math.max);
    // A day: only the hours the board was on, named "7" to "18", so the
    // bars fit across.
    final day = data.period == ReportPeriod.day;
    var first = 0, last = all.length - 1;
    if (day && known.isNotEmpty) {
      first = all.indexWhere((t) => t != null);
      last = all.lastIndexWhere((t) => t != null);
    }
    final temps = all.isEmpty ? <double?>[] : all.sublist(first, last + 1);
    // Many hours: every third named, so the numbers never touch.
    final every = day && temps.length > 14 ? 3 : 1;
    final labels = [
      for (var i = first; i <= last; i++)
        day
            ? (i % every == 0 ? '$i' : '')
            : (i < data.labels.length ? data.labels[i] : ''),
    ];
    final pick = still ? null : onPick;
    return _Panel(
      title: data.tempMeaning,
      subtitle: data.hottest == null
          ? null
          : _Dot(color: _rose, text: data.hottest!),
      children: [
        if (known.isEmpty)
          Text(
            'No temperature readings for this time.',
            style: AppTheme.label(context),
          )
        else
          BarChart(
            data: [
              for (final (i, label) in labels.indexed)
                BarDatum(
                  label: label,
                  value: temps[i],
                  highlight: temps[i] == top,
                ),
            ],
            xAxisTitle: day ? 'Hour of the day' : null,
            unit: ' °C',
            height: still ? 150 : 160,
            barColor: _teal,
            highlightColor: _rose,
            showValues: temps.length <= 8,
            minBarWidth: !still && temps.length > 12 ? 26 : 0,
            onTap: pick,
          ),
        if (pick != null && known.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            'Tap a day to see its readings.',
            style: AppTheme.label(context),
          ),
        ],
      ],
    );
  }
}

/// The report as a 16:9 slide, sideways, with a button to save it.
class _SlideView extends StatefulWidget {
  const _SlideView({required this.data});

  final ReportData data;

  @override
  State<_SlideView> createState() => _SlideViewState();
}

class _SlideViewState extends State<_SlideView> with SidewaysPage {
  final _slide = GlobalKey();

  Future<void> _save() async {
    final messenger = ScaffoldMessenger.of(context);
    final png = await pictureOf(_slide, sharpness: 1.5);
    if (png == null) return;
    await saveFileAs(
      messenger,
      title: 'Save slide',
      name: 'lab-report-${widget.data.period.name}.png',
      bytes: png,
      type: 'image/png',
      failed: 'Could not save the picture.',
    );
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
                    padding: const EdgeInsets.fromLTRB(64, 48, 64, 40),
                    child: Theme(
                      data: AppTheme.light(),
                      // Laid out a little narrower, then grown to fill the
                      // slide (or shrunk, if a report is taller than it), so
                      // the words are big enough to read on a projector.
                      child: FittedBox(
                        alignment: Alignment.topCenter,
                        child: SizedBox(
                          width: 900,
                          child: ReportBody(data: widget.data, wide: true),
                        ),
                      ),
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
