import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../data/daily_insight_store.dart';
import '../data/reading_history.dart';
import '../logic/history_export.dart';
import '../logic/booking_policy.dart';
import '../logic/history_buckets.dart';
import '../logic/lab_time.dart';
import '../models/device_reading.dart';
import '../models/lab_models.dart';
import '../models/lab_records.dart';
import '../state/lab_state.dart';
import '../theme/app_theme.dart';
import '../widgets/action_feedback.dart';
import '../widgets/bar_chart.dart';
import '../widgets/daily_insight_card.dart';
import '../widgets/occupancy_strip.dart';
import '../widgets/status_pill.dart';
import '../widgets/ui_kit.dart';
import 'alert_report_screen.dart';
import 'alerts_screen.dart';
import 'report_screen.dart';

/// What the room did over the last hour or any one day, from the records
/// the controller stores once a minute, plus the alerts raised.
class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  // The short range first: a whole day is 1,440 reads of the free 50,000.
  HistoryRange _range = HistoryRange.lastHour;
  HistoryMetric _metric = HistoryMetric.temperature;
  late Future<List<DeviceReading>> _records = _load();

  /// The day picked for [HistoryRange.day].
  DateTime? _chosen;

  String get _rangeLabel {
    final chosen = _chosen;
    if (_range != HistoryRange.day || chosen == null) return _range.label;
    return '${LabTime.weekdayShort[chosen.weekday - 1]} ${chosen.day} '
        '${LabTime.months[chosen.month - 1]} ${chosen.year}';
  }

  Future<List<DeviceReading>> _load() async {
    final now = DateTime.now();
    return [
      for (final r in await loadReadings(
        since: _range.start(now, chosen: _chosen),
        until: _range.end(now, chosen: _chosen),
      ))
        if (!r.demo) r,
    ];
  }

  void _reload() => _records = _load();

  final _chartKey = GlobalKey();

  String get _fileStem {
    final day = switch (_range) {
      HistoryRange.day => _chosen == null ? 'day' : LabTime.key(_chosen!),
      _ => LabTime.key(LabTime.wall(DateTime.now())),
    };
    return 'lab-${_metric.label.toLowerCase()}-${_range.name}-$day';
  }

  Future<void> _saveBytes(String name, Uint8List bytes, String mime) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await FilePicker.saveFile(
        dialogTitle: 'Save',
        fileName: name,
        bytes: bytes,
        mimeType: mime,
      );
    } catch (error) {
      debugPrint('Not saved: $error');
      showMessage(messenger, 'Could not save the file.');
    }
  }

  /// The chart as it is on screen, sharp enough for slides.
  Future<void> _savePicture() async {
    final messenger = ScaffoldMessenger.of(context);
    final boundary =
        _chartKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null) {
      showMessage(messenger, 'There is no chart to save.');
      return;
    }
    final image = await boundary.toImage(pixelRatio: 3);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    if (png == null) return;
    await _saveBytes('$_fileStem.png', png.buffer.asUint8List(), 'image/png');
  }

  Future<void> _saveReadings({required bool excel}) async {
    final records = await _records;
    final rows = HistoryExport.readingsRows(
      bucketReadings(
        records,
        _range,
        HistoryMetric.temperature,
        now: DateTime.now(),
      ),
    );
    await _saveBytes(
      '$_fileStem.${excel ? 'xlsx' : 'csv'}',
      excel
          ? HistoryExport.excel('Readings', HistoryExport.readingsHeader, rows)
          : HistoryExport.csv(HistoryExport.readingsHeader, rows),
      excel
          ? 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'
          : 'text/csv',
    );
  }

  Future<void> _saveNotes({required bool excel}) async {
    final messenger = ScaffoldMessenger.of(context);
    final notes = await loadAllInsights();
    if (notes.isEmpty) {
      showMessage(messenger, 'No daily notes saved yet.');
      return;
    }
    final rows = HistoryExport.notesRows(notes);
    await _saveBytes(
      'lab-daily-notes.${excel ? 'xlsx' : 'csv'}',
      excel
          ? HistoryExport.excel('Daily notes', HistoryExport.notesHeader, rows)
          : HistoryExport.csv(HistoryExport.notesHeader, rows),
      excel
          ? 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'
          : 'text/csv',
    );
  }

  Future<void> _download() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        Widget item(IconData icon, String title, String value) => ListTile(
          leading: Icon(icon),
          title: Text(title),
          onTap: () => Navigator.of(sheetContext).pop(value),
        );
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              item(Icons.image_outlined, 'Chart as a picture', 'png'),
              item(Icons.table_chart_outlined, '$_rangeLabel as Excel', 'xlsx'),
              item(Icons.description_outlined, '$_rangeLabel as CSV', 'csv'),
              item(
                Icons.auto_awesome_outlined,
                'All daily notes as Excel',
                'notes-xlsx',
              ),
              item(Icons.notes_outlined, 'All daily notes as CSV', 'notes-csv'),
              const SizedBox(height: 8),
            ],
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
      case 'notes-xlsx':
        await _saveNotes(excel: true);
      case 'notes-csv':
        await _saveNotes(excel: false);
    }
  }

  void _setRange(HistoryRange range) {
    if (range == HistoryRange.day) {
      _chooseDay();
      return;
    }
    setState(() {
      _range = range;
      _reload();
    });
  }

  /// Any day back to when records began.
  Future<void> _chooseDay() async {
    final today = DateUtils.dateOnly(DateTime.now());
    final picked = await showDatePicker(
      context: context,
      firstDate: DateTime(2025),
      lastDate: today,
      initialDate: _chosen ?? today.subtract(const Duration(days: 2)),
      helpText: 'Day to show',
    );
    if (!mounted) return;
    setState(() {
      if (picked != null) {
        _chosen = picked;
        _range = HistoryRange.day;
        _reload();
      }
      // Cancelled: the field goes back to what is shown, via its key.
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('History & reports'),
        actions: [
          IconButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const ReportScreen()),
            ),
            tooltip: 'Report',
            icon: const Icon(Icons.insights_outlined),
          ),
          IconButton(
            onPressed: _download,
            tooltip: 'Download',
            icon: const Icon(Icons.download_outlined),
          ),
          IconButton(
            onPressed: () => setState(_reload),
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          children: [
            // Filters use their own labels above each field so no floating
            // label can clip against the card edge.
            SectionCard(
              title: 'Filters',
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
              children: [
                LayoutBuilder(
                  builder: (context, constraints) {
                    final rangeField = _FilterField<HistoryRange>(
                      // A new key resets the field to [_range] after the
                      // date picker is cancelled.
                      key: ValueKey('$_range $_chosen'),
                      label: 'Date range',
                      value: _range,
                      options: HistoryRange.values,
                      labelOf: (r) => r == HistoryRange.day && _chosen != null
                          ? _rangeLabel
                          : r.label,
                      onChanged: _setRange,
                      // Choosing the same item again does not call
                      // onChanged, so the day gets its own button.
                      after: _range == HistoryRange.day
                          ? TextButton.icon(
                              onPressed: _chooseDay,
                              icon: const Icon(Icons.edit_calendar_outlined),
                              label: const Text('Change day'),
                            )
                          : null,
                    );
                    final sensorField = _FilterField<HistoryMetric>(
                      label: 'Sensor',
                      value: _metric,
                      options: HistoryMetric.values,
                      labelOf: (m) => m.label,
                      onChanged: (m) => setState(() => _metric = m),
                    );

                    // Side by side only when both fields stay legible.
                    if (constraints.maxWidth < 380) {
                      return Column(
                        children: [
                          rangeField,
                          const SizedBox(height: 14),
                          sensorField,
                        ],
                      );
                    }
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: rangeField),
                        const SizedBox(width: 14),
                        Expanded(child: sensorField),
                      ],
                    );
                  },
                ),
              ],
            ),
            const SizedBox(height: 20),
            FutureBuilder<List<DeviceReading>>(
              future: _records,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Padding(
                    padding: EdgeInsets.all(32),
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                if (snapshot.hasError) {
                  return _Notice(
                    icon: Icons.cloud_off_outlined,
                    text:
                        'Records could not be loaded. Check the connection '
                        'and tap refresh.',
                  );
                }
                final records = snapshot.data ?? const <DeviceReading>[];
                if (records.isEmpty) {
                  return _Notice(
                    icon: Icons.hourglass_empty,
                    text:
                        'No records for ${_rangeLabel.toLowerCase()}. '
                        'The board stores one every minute while it is on '
                        'and connected.',
                  );
                }
                return Column(
                  children: [
                    RepaintBoundary(
                      key: _chartKey,
                      child: SectionCard(
                        title: _metric.label,
                        action: Text(
                          _rangeLabel,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: AppTheme.muted(context)),
                        ),
                        padding: const EdgeInsets.fromLTRB(14, 16, 14, 14),
                        children: [
                          if (_metric == HistoryMetric.occupancy)
                            _OccupancyView(records: records, range: _range)
                          else
                            _TrendChart(
                              buckets: bucketReadings(
                                records,
                                _range,
                                _metric,
                                now: DateTime.now(),
                              ),
                              metric: _metric,
                              range: _range,
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),
                    _Summary(records: records, label: _rangeLabel),
                  ],
                );
              },
            ),
            const SizedBox(height: 26),
            _AlertHistory(alerts: LabScope.of(context).alerts),
            const SizedBox(height: 26),
            const _Attendance(),
            const SizedBox(height: 26),
            const _DailyNotes(),
          ],
        ),
      ),
    );
  }
}

/// Everything the board measured in one bar's stretch of time.
Future<void> showBucketDetails(
  BuildContext context,
  HistoryBucket bucket,
  HistoryRange range,
) {
  final records = bucket.records;
  double? average(double? Function(DeviceReading) of) {
    final values = [for (final r in records) ?of(r)];
    return values.isEmpty
        ? null
        : values.reduce((a, b) => a + b) / values.length;
  }

  double? highest(double? Function(DeviceReading) of) {
    final values = [for (final r in records) ?of(r)];
    return values.isEmpty ? null : values.reduce((a, b) => a > b ? a : b);
  }

  String show(double? v, String unit, {int decimals = 0}) =>
      v == null ? '—' : '${v.toStringAsFixed(decimals)}$unit';

  final temp = average((r) => r.temperatureC);
  final hot = highest((r) => r.temperatureC);
  final humidity = average((r) => r.humidityPercent);
  final light = average((r) => r.lightLux);
  final smoke = average((r) => r.smokeMilliVolts.toDouble());
  final smokeTop = highest((r) => r.smokeMilliVolts.toDouble());
  final inUse = records.where((r) => r.radarPresent || r.pirMotion).length;
  final length = range == HistoryRange.lastHour ? 5 : 60;
  final start = bucket.label;

  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '$start · $length minutes',
              style: Theme.of(sheetContext).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            if (records.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Text('No records: the board was off or offline.'),
              )
            else
              ...ruledList(sheetContext, [
                DataRow2(
                  label: 'Temperature',
                  value:
                      '${show(temp, ' °C', decimals: 1)} '
                      '(up to ${show(hot, ' °C', decimals: 1)})',
                ),
                DataRow2(label: 'Humidity', value: show(humidity, '%')),
                DataRow2(label: 'Light', value: show(light, ' lux')),
                DataRow2(
                  label: 'Smoke sensor',
                  value:
                      '${show(smoke, ' mV')} (up to ${show(smokeTop, ' mV')})',
                ),
                DataRow2(
                  label: 'Someone in',
                  value: '$inUse of ${records.length} min',
                ),
              ]),
          ],
        ),
      ),
    ),
  );
}

/// A short message in place of the chart.
class _Notice extends StatelessWidget {
  const _Notice({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final muted = AppTheme.muted(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Row(
          children: [
            Icon(icon, color: muted),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                text,
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: muted),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Counts that answer "how was the room used": each record is one minute.
class _Summary extends StatelessWidget {
  const _Summary({required this.records, required this.label});

  final List<DeviceReading> records;

  /// What range the records are, e.g. "Today".
  final String label;

  static String _duration(int minutes) =>
      minutes < 60 ? '$minutes min' : '${minutes ~/ 60} h ${minutes % 60} min';

  @override
  Widget build(BuildContext context) {
    final inUse = records.where((r) => r.radarPresent || r.pirMotion).length;
    final temps = [for (final r in records) ?r.temperatureC];
    final peakTemp = temps.isEmpty
        ? null
        : temps.reduce((a, b) => a > b ? a : b);
    // The level the board alarms at, as the administrator set it.
    final hot =
        peakTemp != null &&
        peakTemp >= LabScope.of(context).settings.heatAlarmC;

    String hourOf(DeviceReading? r) => r == null
        ? ''
        : ' at ${LabTime.clock(LabTime.minuteOf(LabTime.wall(r.recordedAt)))}';
    DeviceReading? hottest;
    for (final r in records) {
      final t = r.temperatureC;
      if (t != null && (hottest == null || t > hottest.temperatureC!)) {
        hottest = r;
      }
    }
    final theme = Theme.of(context);

    Widget line(IconData icon, String label, String value, [Widget? pill]) =>
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(
            children: [
              Icon(icon, color: theme.colorScheme.primary),
              const SizedBox(width: 12),
              Expanded(child: Text(label, style: theme.textTheme.bodyLarge)),
              Text(
                value,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              if (pill != null) ...[const SizedBox(width: 8), pill],
            ],
          ),
        );

    return SectionCard(
      title: 'In short · ${label.toLowerCase()}',
      children: ruledList(context, [
        line(
          Icons.thermostat,
          'Hottest',
          peakTemp == null
              ? '—'
              : '${peakTemp.toStringAsFixed(1)} °C${hourOf(hottest)}',
          StatusPill(
            level: hot ? StatusLevel.critical : StatusLevel.normal,
            text: hot ? 'Too hot' : 'Normal',
          ),
        ),
        line(Icons.groups_outlined, 'Someone in the room', _duration(inUse)),
        line(
          Icons.meeting_room_outlined,
          'Room empty',
          _duration(records.length - inUse),
        ),
        line(Icons.wifi, 'Board was on', _duration(records.length)),
      ]),
    );
  }
}

/// The alerts on record, newest first.
class _AlertHistory extends StatelessWidget {
  const _AlertHistory({required this.alerts});

  final List<AlertItem> alerts;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = AppTheme.muted(context);

    return SectionCard(
      title: 'Alert history',
      children: alerts.isEmpty
          ? [
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Text(
                  'No alerts on record.',
                  style: theme.textTheme.bodyMedium?.copyWith(color: muted),
                ),
              ),
            ]
          : ruledList(context, [
              for (final alert in alerts.take(earlierShown))
                InkWell(
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => AlertReportScreen(alertId: alert.id),
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          alert.title,
                          style: theme.textTheme.bodyLarge?.copyWith(
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          [
                            LabTime.stamp(
                              alert.occurredAt,
                              LabScope.of(context).now,
                            ),
                            ?alert.acknowledgedBy,
                            if (alert.demo) 'demo',
                          ].join(' · '),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: muted,
                          ),
                        ),
                        const SizedBox(height: 6),
                        StatusPill(
                          level: switch (alert.stage) {
                            AlertStage.confirmed => StatusLevel.critical,
                            AlertStage.suspected ||
                            AlertStage.clear ||
                            AlertStage.fault => StatusLevel.warning,
                            AlertStage.legacy => StatusLevel.offline,
                            _ => StatusLevel.normal,
                          },
                          text: alert.stage.label,
                        ),
                      ],
                    ),
                  ),
                ),
              if (alerts.length > earlierShown)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const AllAlertsScreen(),
                      ),
                    ),
                    icon: const Icon(Icons.chevron_right),
                    label: Text('Show all ${alerts.length}'),
                  ),
                ),
            ]),
    );
  }
}

/// Who did not come, or came late, to classes and bookings: one list,
/// newest first. Demo records are not counted.
class _Attendance extends StatelessWidget {
  const _Attendance();

  @override
  Widget build(BuildContext context) {
    final lab = LabScope.of(context);
    final theme = Theme.of(context);
    final rows = <({String date, int start, Widget child})>[];

    for (final item in lab.attendance) {
      if (item.demo || item.result != AttendanceResult.noShow) continue;
      rows.add((
        date: item.date,
        start: item.start,
        child: _AttendanceRow(
          icon: Icons.school_outlined,
          title: item.title,
          when:
              '${LabTime.date(DateTime.parse('${item.date}T00:00:00Z'))}, '
              '${LabTime.clock(item.start)}',
          status: 'Nobody came',
          level: StatusLevel.warning,
        ),
      ));
    }
    for (final record in lab.bookingRecords) {
      final outcome = lab.outcomeOf(record);
      if (outcome != BookingOutcome.late && outcome != BookingOutcome.noShow) {
        continue;
      }
      final b = record.booking;
      final late = outcome == BookingOutcome.late;
      final excused = record.excusedBy;
      rows.add((
        date: b.date,
        start: b.startMinute,
        child: _AttendanceRow(
          icon: Icons.event_available_outlined,
          title: '${b.byName} · ${b.purpose}',
          when: '${LabTime.date(b.day)}, ${LabTime.clock(b.startMinute)}',
          status: late
              ? 'Late'
              : excused != null
              ? 'Did not come, excused'
              : 'Did not come',
          level: late || excused != null
              ? StatusLevel.offline
              : StatusLevel.warning,
          action: lab.isAdmin && !late && excused == null
              ? TextButton(
                  onPressed: () => runAction(
                    context,
                    lab.excuseBooking(record),
                    done: 'Excused. It does not count.',
                  ),
                  child: const Text('Excuse'),
                )
              : null,
        ),
      ));
    }
    rows.sort((x, y) {
      final byDate = y.date.compareTo(x.date);
      return byDate != 0 ? byDate : y.start.compareTo(x.start);
    });

    return SectionCard(
      title: 'Attendance',
      children: rows.isEmpty
          ? [
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Text(
                  'Everyone came.',
                  style: theme.textTheme.bodyMedium,
                ),
              ),
            ]
          : ruledList(context, [for (final r in rows.take(30)) r.child]),
    );
  }
}

class _AttendanceRow extends StatelessWidget {
  const _AttendanceRow({
    required this.icon,
    required this.title,
    required this.when,
    required this.status,
    required this.level,
    this.action,
  });

  final IconData icon;
  final String title, when, status;
  final StatusLevel level;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: [
          Icon(icon, color: AppTheme.muted(context)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.titleSmall),
                Text(when, style: AppTheme.label(context)),
                const SizedBox(height: 4),
                StatusPill(level: level, text: status),
              ],
            ),
          ),
          ?action,
        ],
      ),
    );
  }
}

/// Every day's note (A3), to read again.
class _DailyNotes extends StatefulWidget {
  const _DailyNotes();

  @override
  State<_DailyNotes> createState() => _DailyNotesState();
}

class _DailyNotesState extends State<_DailyNotes> {
  late final Future<List<DailyInsight>> _notes = loadAllInsights();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<DailyInsight>>(
      future: _notes,
      builder: (context, snap) {
        final notes = snap.data ?? const <DailyInsight>[];
        return SectionCard(
          title: 'Daily notes',
          children: notes.isEmpty
              ? [
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    child: Text(
                      snap.connectionState == ConnectionState.done
                          ? 'No notes yet.'
                          : 'Loading.',
                    ),
                  ),
                ]
              : ruledList(context, [
                  for (final n in notes.take(14))
                    InkWell(
                      onTap: () => showDailyNote(context, n),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Row(
                          children: [
                            const Icon(Icons.auto_awesome_outlined),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    LabTime.date(
                                      DateTime.parse('${n.day}T00:00:00Z'),
                                    ),
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleSmall,
                                  ),
                                  Text(
                                    n.text,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTheme.label(context),
                                  ),
                                ],
                              ),
                            ),
                            const Icon(Icons.chevron_right),
                          ],
                        ),
                      ),
                    ),
                ]),
        );
      },
    );
  }
}

/// Someone in or not, as Yes / No over the time shown: no percentages.
class _OccupancyView extends StatelessWidget {
  const _OccupancyView({required this.records, required this.range});

  final List<DeviceReading> records;
  final HistoryRange range;

  @override
  Widget build(BuildContext context) {
    final lab = LabScope.of(context);
    final minutes = occupancyMinutes(records);
    final inUse = minutes.values.where((v) => v).length;
    final nowMinute = LabTime.minuteOf(lab.labNow);
    final (int from, int to) = switch (range) {
      HistoryRange.lastHour => (
        (nowMinute - 60).clamp(0, 1439),
        nowMinute.clamp(60, 1440),
      ),
      _ => (
        0,
        range == HistoryRange.today ? (nowMinute + 1).clamp(60, 1440) : 1440,
      ),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Someone in for ${LabTime.hours(inUse)}',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 12),
        OccupancyStrip(
          minutes: minutes,
          from: from,
          to: to,
          now: range == HistoryRange.today || range == HistoryRange.lastHour
              ? nowMinute
              : null,
        ),
        const SizedBox(height: 8),
        const OccupancyKey(),
      ],
    );
  }
}

/// A labelled dropdown whose label sits above the field rather than floating
/// on its border, so it can never clip against a container edge.
class _FilterField<T> extends StatelessWidget {
  const _FilterField({
    super.key,
    this.after,
    required this.label,
    required this.value,
    required this.options,
    required this.labelOf,
    required this.onChanged,
  });

  final String label;
  final T value;
  final List<T> options;
  final String Function(T) labelOf;
  final ValueChanged<T> onChanged;

  /// Shown under the field, e.g. "Change dates".
  final Widget? after;

  @override
  Widget build(BuildContext context) {
    final after = this.after;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: AppTheme.label(context)),
        const SizedBox(height: 6),
        DropdownButtonFormField<T>(
          initialValue: value,
          isExpanded: true,
          decoration: const InputDecoration(
            contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          ),
          items: [
            for (final option in options)
              DropdownMenuItem(
                value: option,
                child: Text(labelOf(option), overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (selected) {
            if (selected != null) onChanged(selected);
          },
        ),
        ?after,
      ],
    );
  }
}

/// The selected reading as a bar chart, with the peak called out.
class _TrendChart extends StatelessWidget {
  const _TrendChart({
    required this.buckets,
    required this.metric,
    required this.range,
  });

  final List<HistoryBucket> buckets;
  final HistoryMetric metric;
  final HistoryRange range;

  String _format(double v) => metric == HistoryMetric.temperature
      ? '${v.toStringAsFixed(1)}${metric.unit}'
      : '${v.toStringAsFixed(0)}${metric.unit}';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = AppTheme.muted(context);
    if (buckets.isEmpty) {
      return Text(
        'No ${metric.label.toLowerCase()} readings in this range.',
        style: theme.textTheme.bodyMedium?.copyWith(color: muted),
      );
    }

    final values = [for (final b in buckets) ?b.value];
    if (values.isEmpty) {
      return Text(
        'No ${metric.label.toLowerCase()} readings in this range.',
        style: theme.textTheme.bodyMedium?.copyWith(color: muted),
      );
    }
    final peak = values.reduce((a, b) => a > b ? a : b);
    final lowest = values.reduce((a, b) => a < b ? a : b);
    final average = values.reduce((a, b) => a + b) / values.length;
    final peakColor = metric == HistoryMetric.temperature
        ? StatusLevel.warning.color(context)
        : theme.colorScheme.primary;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        BarChart(
          data: [
            for (final b in buckets)
              BarDatum(
                label: b.label,
                value: b.value,
                highlight: b.value == peak,
              ),
          ],
          unit: metric.unit,
          height: 200,
          yAxisTitle: metric == HistoryMetric.occupancy
              ? '% of time in use'
              : 'Average ${metric.label.toLowerCase()} (${metric.unit.trim()})',
          xAxisTitle: range == HistoryRange.lastHour
              ? 'Time (each bar = 5 minutes)'
              : 'Hour (each bar = 1 hour; empty = no records)',
          highlightColor: peakColor,
          // Shares and counts start at zero; temperature does not, and
          // plotting it from zero would flatten the whole series.
          baselineAtZero: metric != HistoryMetric.temperature,
          startAtEnd: range == HistoryRange.today,
          onTap: (i) => showBucketDetails(context, buckets[i], range),
        ),
        const SizedBox(height: 14),
        Divider(height: 1, color: AppTheme.line(context)),
        const SizedBox(height: 12),
        Row(
          children: [
            _Figure(label: 'Peak', value: _format(peak), color: peakColor),
            _Figure(label: 'Average', value: _format(average)),
            _Figure(label: 'Lowest', value: _format(lowest)),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          '${range == HistoryRange.lastHour ? '5-minute' : 'Hourly'} '
          'averages from the board'
          '${metric == HistoryMetric.occupancy ? ' · share of time in use' : ''}',
          style: theme.textTheme.bodySmall?.copyWith(color: muted),
        ),
      ],
    );
  }
}

/// One summary figure under the chart.
class _Figure extends StatelessWidget {
  const _Figure({required this.label, required this.value, this.color});

  final String label;
  final String value;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: AppTheme.label(context)),
          const SizedBox(height: 4),
          Text(
            value,
            style: theme.textTheme.titleSmall?.copyWith(
              color: color,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}
