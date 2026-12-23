import 'package:flutter/material.dart';

import '../data/camera_records.dart';
import '../logic/lab_time.dart';
import '../models/lab_records.dart';
import '../theme/app_theme.dart';

/// What an alarm photo is about, to sort a long list by.
enum AlarmPhotoKind {
  gas('Gas', Icons.air),
  heat('Heat', Icons.thermostat),
  test('Tests', Icons.science_outlined),
  other('Other', Icons.notifications_outlined);

  const AlarmPhotoKind(this.label, this.icon);

  final String label;
  final IconData icon;

  /// Demo photos and alarms marked as a test are tests; otherwise what the
  /// alarm was about.
  static AlarmPhotoKind of(KeptPhoto photo, AlertItem? alert) {
    if (photo.demo || alert?.outcome == CheckOutcome.test) return test;
    final title = alert?.title.toLowerCase() ?? '';
    if (title.contains('gas') || title.contains('smoke')) return gas;
    if (alert?.category == AlertCategory.temperature ||
        title.contains('hot') ||
        title.contains('heat')) {
      return heat;
    }
    return alert?.category == AlertCategory.safety ? gas : other;
  }
}

/// Every alarm's photo: sorted by kind, grouped by day, a few at a time.
class AlarmPhotoList extends StatefulWidget {
  const AlarmPhotoList({
    super.key,
    required this.photos,
    required this.alerts,
    required this.now,
    required this.onOpen,
    required this.onEnlarge,
  });

  /// Newest first.
  final List<KeptPhoto> photos;
  final List<AlertItem> alerts;
  final DateTime now;
  final void Function(String alertId) onOpen;
  final void Function(KeptPhoto photo) onEnlarge;

  /// How many show before "Show more", and how many more each time.
  static const int first = 5;
  static const int step = 10;

  @override
  State<AlarmPhotoList> createState() => _AlarmPhotoListState();
}

class _AlarmPhotoListState extends State<AlarmPhotoList> {
  AlarmPhotoKind? _kind;
  int _shown = AlarmPhotoList.first;

  AlertItem? _alertOf(KeptPhoto p) {
    final id = p.eventId;
    if (id == null || id.isEmpty) return null;
    for (final a in widget.alerts) {
      if (a.id == id) return a;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final rows = [
      for (final p in widget.photos)
        (photo: p, alert: _alertOf(p), kind: AlarmPhotoKind.of(p, _alertOf(p))),
    ];
    final counts = <AlarmPhotoKind, int>{};
    for (final r in rows) {
      counts[r.kind] = (counts[r.kind] ?? 0) + 1;
    }
    final kind = counts.containsKey(_kind) ? _kind : null;
    final picked = [
      for (final r in rows)
        if (kind == null || r.kind == kind) r,
    ];
    final shown = picked.take(_shown).toList();

    // Day headings: Today, Yesterday, then the date.
    final today = LabTime.wall(widget.now);
    final yesterday = today.subtract(const Duration(days: 1));
    String dayOf(DateTime? at) {
      if (at == null) return 'Time unknown';
      final w = LabTime.wall(at);
      if (LabTime.key(w) == LabTime.key(today)) return 'Today';
      if (LabTime.key(w) == LabTime.key(yesterday)) return 'Yesterday';
      return w.year == today.year
          ? LabTime.date(w)
          : '${LabTime.date(w)} ${w.year}';
    }

    final children = <Widget>[];
    String? lastDay;
    for (final r in shown) {
      final day = dayOf(r.photo.takenAt);
      if (day != lastDay) {
        final inDay = picked.where((x) => dayOf(x.photo.takenAt) == day).length;
        children.add(
          Padding(
            padding: EdgeInsets.only(top: lastDay == null ? 4 : 14, bottom: 2),
            child: Text(
              '$day · $inDay',
              style: theme.textTheme.labelLarge?.copyWith(
                color: AppTheme.muted(context),
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        );
        lastDay = day;
      }
      children.add(
        _PhotoRow(
          photo: r.photo,
          alert: r.alert,
          kind: r.kind,
          onOpen: switch (r.photo.eventId) {
            final id? when id.isNotEmpty => () => widget.onOpen(id),
            _ => null,
          },
          onEnlarge: () => widget.onEnlarge(r.photo),
        ),
      );
    }

    final left = picked.length - shown.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (counts.length > 1)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _chip(context, null, 'All', rows.length, kind == null),
                for (final k in AlarmPhotoKind.values)
                  if (counts[k] case final n?)
                    _chip(context, k, k.label, n, kind == k),
              ],
            ),
          ),
        ...children,
        if (left > 0 || shown.length > AlarmPhotoList.first)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              children: [
                if (left > 0)
                  TextButton.icon(
                    onPressed: () =>
                        setState(() => _shown += AlarmPhotoList.step),
                    icon: const Icon(Icons.expand_more),
                    label: Text('Show more ($left)'),
                  ),

                if (shown.length > AlarmPhotoList.first)
                  TextButton(
                    onPressed: () =>
                        setState(() => _shown = AlarmPhotoList.first),
                    child: const Text('Show less'),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _chip(
    BuildContext context,
    AlarmPhotoKind? k,
    String label,
    int n,
    bool on,
  ) {
    return Padding(
      padding: const EdgeInsets.only(right: 8, bottom: 6),
      child: FilterChip(
        avatar: k == null ? null : Icon(k.icon, size: 18),
        label: Text('$label $n'),
        selected: on,
        showCheckmark: false,
        onSelected: (_) => setState(() {
          _kind = k;
          _shown = AlarmPhotoList.first;
        }),
      ),
    );
  }
}

/// One alarm photo: the picture (tap to enlarge), the time, what it was,
/// and the whole row opens the alarm.
class _PhotoRow extends StatelessWidget {
  const _PhotoRow({
    required this.photo,
    required this.alert,
    required this.kind,
    required this.onOpen,
    required this.onEnlarge,
  });

  final KeptPhoto photo;
  final AlertItem? alert;
  final AlarmPhotoKind kind;
  final VoidCallback? onOpen;
  final VoidCallback onEnlarge;

  /// Old alarms were called smoke; the room's sensor is a gas sensor.
  static String _title(AlertItem? a, AlarmPhotoKind kind) {
    if (a == null) return kind == AlarmPhotoKind.test ? 'Demo alarm' : 'Alarm';
    final title = a.title.replaceAll('Smoke', 'Gas').replaceAll('smoke', 'gas');
    // A test must not read like a real gas alarm (the user's review,
    // 2026-12-21): say so in the title, not only with the small icon.
    if (kind != AlarmPhotoKind.test) return title;
    return a.demo ? 'Demo: $title' : 'Test: $title';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final at = photo.takenAt;
    final outcome = switch (alert?.outcome) {
      CheckOutcome.real => 'Real',
      CheckOutcome.falseAlarm => 'False alarm',
      _ => null,
    };
    return InkWell(
      onTap: onOpen,
      borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Semantics(
              button: true,
              label: 'Enlarge the alarm photo',
              child: GestureDetector(
                onTap: onEnlarge,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
                  child: SizedBox(
                    width: 88,
                    height: 66,
                    child: ColoredBox(
                      color: const Color(0xFF13171D),
                      child: Image.memory(
                        photo.bytes,
                        fit: BoxFit.cover,
                        gaplessPlayback: true,
                        cacheWidth: 264,
                        errorBuilder: (_, _, _) => const Icon(
                          Icons.broken_image_outlined,
                          color: Colors.white70,
                        ),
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
                  Row(
                    children: [
                      Icon(kind.icon, size: 16, color: scheme.primary),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          _title(alert, kind),
                          style: theme.textTheme.titleSmall,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    [
                      at == null
                          ? 'Time unknown'
                          : LabTime.clockAt(at),
                      ?outcome,
                    ].join(' · '),
                    style: AppTheme.label(context),
                  ),
                ],
              ),
            ),
            if (onOpen != null)
              Icon(Icons.chevron_right, color: AppTheme.muted(context)),
          ],
        ),
      ),
    );
  }
}
