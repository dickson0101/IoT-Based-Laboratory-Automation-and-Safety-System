import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../logic/history_export.dart';
import '../logic/history_slots.dart';
import '../logic/lab_time.dart';
import '../models/device_reading.dart';
import '../theme/app_theme.dart';
import '../widgets/file_actions.dart';
import '../widgets/slot_chart.dart';
import '../widgets/ui_kit.dart';

/// Every reading of one day, under the day's report: the whole day by the
/// hour, an hour tapped for its minutes, a minute tapped for its seconds
/// (the user's design, 2026-12-22). One sensor at a time.
class ReadingsSection extends StatefulWidget {
  const ReadingsSection({super.key, required this.readings, required this.day});

  /// The whole day's records. Demo mode only pretends the time of day: its
  /// sensor readings are real, so they are here though the report above
  /// does not count them.
  final List<DeviceReading> readings;

  /// The lab day (UTC midnight of its date).
  final DateTime day;

  @override
  State<ReadingsSection> createState() => _ReadingsSectionState();
}

class _ReadingsSectionState extends State<ReadingsSection> {
  HistoryMetric _metric = HistoryMetric.temperature;
  HistoryLevel _level = HistoryLevel.day;

  /// Seconds since midnight where the open hour or minute begins.
  int _from = 0;

  /// The day's samples of each sensor looked at so far.
  final _samples = <HistoryMetric, List<HistorySample>>{};

  final _chartKey = GlobalKey();

  @override
  void didUpdateWidget(ReadingsSection old) {
    super.didUpdateWidget(old);
    if (old.readings != widget.readings) _samples.clear();
    if (old.day != widget.day) {
      _level = HistoryLevel.day;
      _from = 0;
    }
  }

  List<HistorySample> get _all =>
      _samples[_metric] ??= samplesOf(widget.readings, _metric);

  int get _until => _from + _level.count * _level.seconds;

  void _show(HistoryLevel level, int second) => setState(() {
    _level = level;
    _from = switch (level) {
      HistoryLevel.day => 0,
      HistoryLevel.hour => second ~/ 3600 * 3600,
      HistoryLevel.minute => second ~/ 60 * 60,
    };
  });

  void _up() => _show(
    _level == HistoryLevel.minute ? HistoryLevel.hour : HistoryLevel.day,
    _from,
  );

  String get _dayLabel {
    final d = widget.day;
    return '${LabTime.weekdayShort[d.weekday - 1]} ${d.day} '
        '${LabTime.months[d.month - 1]} ${d.year}';
  }

  String get _fileStem {
    final part = switch (_level) {
      HistoryLevel.day => '',
      HistoryLevel.hour => '-${LabTime.two(_from ~/ 3600)}h',
      HistoryLevel.minute =>
        '-${LabTime.two(_from ~/ 3600)}h${LabTime.two(_from ~/ 60 % 60)}',
    };
    return 'lab-${_metric.label.toLowerCase()}-${LabTime.key(widget.day)}'
        '$part';
  }

  Future<void> _saveBytes(String name, Uint8List bytes, String type) =>
      saveFileAs(
        ScaffoldMessenger.of(context),
        title: 'Save',
        name: name,
        bytes: bytes,
        type: type,
      );

  /// The chart as it is on screen, sharp enough for slides.
  Future<void> _savePicture() async {
    final messenger = ScaffoldMessenger.of(context);
    final png = await pictureOf(_chartKey, sharpness: 3);
    if (png == null) {
      showMessage(messenger, 'There is no chart to save.');
      return;
    }
    if (mounted) await _saveBytes('$_fileStem.png', png, 'image/png');
  }

  /// What is on screen as a table: every minute of the day or hour, or
  /// every second of the minute.
  Future<void> _saveReadings({required bool excel}) async {
    final seconds = _level == HistoryLevel.minute;
    final header = seconds
        ? HistoryExport.secondsHeader
        : HistoryExport.readingsHeader;
    final rows = seconds
        ? HistoryExport.secondsRows(widget.readings, _from)
        : HistoryExport.readingsRows([
            for (final r in widget.readings)
              if (secondOf(r) >= _from && secondOf(r) < _until) r,
          ]);
    await _saveBytes(
      '$_fileStem.${excel ? 'xlsx' : 'csv'}',
      excel
          ? HistoryExport.excel('Readings', header, rows)
          : HistoryExport.csv(header, rows),
      excel ? excelType : csvType,
    );
  }

  Future<void> _download() async {
    final each = _level == HistoryLevel.minute ? 'second' : 'minute';
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) {
        Widget item(IconData icon, String title, String value) => ListTile(
          leading: Icon(icon),
          title: Text(title),
          onTap: () => Navigator.of(sheetContext).pop(value),
        );
        return SafeArea(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                  child: Text(switch (_level) {
                    HistoryLevel.day => _dayLabel,
                    HistoryLevel.hour =>
                      '$_dayLabel, ${clockOf(_from)} to ${clockOf(_until)}',
                    HistoryLevel.minute => '$_dayLabel, ${clockOf(_from)}',
                  }, style: Theme.of(sheetContext).textTheme.titleMedium),
                ),
                item(Icons.image_outlined, 'Chart as a picture (PNG)', 'png'),
                item(
                  Icons.grid_on_outlined,
                  'Every $each as Excel (.xlsx)',
                  'xlsx',
                ),
                item(Icons.description_outlined, 'Every $each as CSV', 'csv'),
                const SizedBox(height: 8),
              ],
            ),
          ),
        );
      },
    );
    switch (choice) {
      case 'png':
        await _savePicture();
      case 'xlsx':
        await _saveReadings(excel: true);
      case 'csv':
        await _saveReadings(excel: false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final demo = widget.readings
        .where((r) => r.demo && secondOf(r) >= _from && secondOf(r) < _until)
        .length;
    return PopScope(
      // Back goes up one level first, then leaves the report.
      canPop: _level == HistoryLevel.day,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _up();
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Every reading',
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              if (widget.readings.isNotEmpty)
                IconButton(
                  tooltip: 'Download',
                  onPressed: _download,
                  icon: const Icon(Icons.download_outlined),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              for (final m in HistoryMetric.values)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: PillTab(
                      label: m.label,
                      chosen: _metric == m,
                      onTap: () => setState(() => _metric = m),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          if (widget.readings.isEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Text(
                  'No records for $_dayLabel. The board keeps them while it '
                  'is on and connected.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: AppTheme.muted(context),
                  ),
                ),
              ),
            )
          else
            RepaintBoundary(
              key: _chartKey,
              child: SectionCard(
                title: '${_metric.label} · $_dayLabel',
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
                children: [
                  _Path(
                    level: _level,
                    from: _from,
                    onShow: _show,
                    earlier: _neighbour(-1),
                    later: _neighbour(1),
                  ),
                  _body(context),
                  if (demo > 0) ...[
                    const SizedBox(height: 10),
                    Text(
                      '$demo min in demo mode, not counted in the report above.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: AppTheme.muted(context),
                      ),
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// Opens the hour or minute next to this one; null at the ends of the day.
  VoidCallback? _neighbour(int by) {
    final to = _from + by * _level.count * _level.seconds;
    return _level == HistoryLevel.day || to < 0 || to >= 86400
        ? null
        : () => _show(_level, to);
  }

  Widget _body(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: AppTheme.muted(context),
    );
    final here = [
      for (final s in _all)
        if (s.at >= _from && s.at < _until) s,
    ];
    if (here.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 32),
        child: Text('Nothing recorded here.', style: muted),
      );
    }
    final top = here.reduce((a, b) => b.value > a.value ? b : a);
    final low = here.reduce((a, b) => b.value < a.value ? b : a);
    final occupancy = _metric == HistoryMetric.occupancy;
    final minute = _level == HistoryLevel.minute;
    // Records from before the board kept the seconds.
    final onlyOne = minute && here.length == 1;
    final next = minute ? null : HistoryLevel.values[_level.index + 1];
    final minutesIn = {
      for (final s in here)
        if (s.value > 0) s.at ~/ 60,
    }.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (occupancy)
          _Figure(
            label: 'Someone in',
            value: minute
                ? '${here.where((s) => s.value > 0).length} of '
                      '${here.length} seconds'
                : LabTime.hours(minutesIn),
          )
        else if (top.value == low.value)
          _Figure(
            label: onlyOne ? 'Reading' : 'The same all through',
            value: _metric.show(top.value),
          )
        else
          Row(
            children: [
              Expanded(
                child: _Figure(
                  label: 'Highest, ${clockOf(top.at, seconds: minute)}',
                  value: _metric.show(top.value),
                  // Straight to it.
                  onTap: minute
                      ? null
                      : () => _show(HistoryLevel.minute, top.at),
                ),
              ),
              Expanded(
                child: _Figure(
                  label: 'Lowest, ${clockOf(low.at, seconds: minute)}',
                  value: _metric.show(low.value),
                ),
              ),
            ],
          ),
        const SizedBox(height: 6),
        if (onlyOne)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text(
              'This minute has one reading. Seconds are kept in newer records.',
              style: muted,
            ),
          )
        else
          SlotChart(
            slots: slotsOf(_all, _metric, _level, _from),
            metric: _metric,
            level: _level,
            onOpen: next == null ? null : (slot) => _show(next, slot.start),
          ),
        if (!onlyOne)
          Text(switch (_level) {
            HistoryLevel.day => 'Tap an hour to see its minutes.',
            HistoryLevel.hour => 'Tap a minute to see its seconds.',
            HistoryLevel.minute => 'Tap or slide to read any second.',
          }, style: muted),
      ],
    );
  }
}

/// Where the chart is: "Whole day › 15:00 › 15:22". Each step goes back
/// there; the arrows go to the hour or minute beside this one.
class _Path extends StatelessWidget {
  const _Path({
    required this.level,
    required this.from,
    required this.onShow,
    required this.earlier,
    required this.later,
  });

  final HistoryLevel level;
  final int from;
  final void Function(HistoryLevel level, int second) onShow;
  final VoidCallback? earlier, later;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget step(HistoryLevel to, String text) => to == level
        ? Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              text,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
          )
        : TextButton(
            onPressed: () => onShow(to, from),
            style: TextButton.styleFrom(
              minimumSize: const Size(44, 48),
              padding: const EdgeInsets.symmetric(horizontal: 4),
            ),
            child: Text(text),
          );
    final arrow = Icon(
      Icons.chevron_right,
      size: 18,
      color: AppTheme.muted(context),
    );
    return SizedBox(
      height: 48,
      child: Row(
        children: [
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Row(
                children: [
                  step(HistoryLevel.day, 'Whole day'),
                  if (level != HistoryLevel.day) ...[
                    arrow,
                    step(HistoryLevel.hour, clockOf(from ~/ 3600 * 3600)),
                  ],
                  if (level == HistoryLevel.minute) ...[
                    arrow,
                    step(HistoryLevel.minute, clockOf(from)),
                  ],
                ],
              ),
            ),
          ),
          if (level != HistoryLevel.day) ...[
            IconButton(
              tooltip: 'Earlier ${level.name}',
              onPressed: earlier,
              icon: const Icon(Icons.chevron_left),
            ),
            IconButton(
              tooltip: 'Later ${level.name}',
              onPressed: later,
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ],
      ),
    );
  }
}

/// One summary figure over the chart.
class _Figure extends StatelessWidget {
  const _Figure({required this.label, required this.value, this.onTap});

  final String label;
  final String value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 4, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: AppTheme.label(context)),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                children: [
                  Text(
                    value,
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  if (onTap != null)
                    Icon(Icons.chevron_right, color: AppTheme.muted(context)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
