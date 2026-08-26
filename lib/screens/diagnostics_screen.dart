import 'package:flutter/material.dart';

import '../data/mock_data.dart';
import '../models/diagnostic_models.dart';
import '../models/lab_models.dart';
import '../state/lab_state.dart';
import '../theme/app_theme.dart';
import '../widgets/sensor_status_card.dart';
import '../widgets/ui_kit.dart';

/// What went wrong, and what the system did about it.
///
/// Every failure branch in the control flow — a sensor that would not read, a
/// refused command, an undelivered alert, a period offline — leaves a record
/// here. Without it those branches are invisible: the room quietly runs on a
/// stale reading and nobody can explain, afterwards, why it behaved as it did.
class DiagnosticsScreen extends StatefulWidget {
  const DiagnosticsScreen({super.key});

  @override
  State<DiagnosticsScreen> createState() => _DiagnosticsScreenState();
}

class _DiagnosticsScreenState extends State<DiagnosticsScreen> {
  /// Null shows everything; otherwise one kind of fault.
  FaultKind? _filter;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = AppTheme.muted(context);
    final state = LabScope.of(context);

    final all = MockData.faults;
    final shown = _filter == null
        ? all
        : all.where((f) => f.kind == _filter).toList();

    final unresolved = all
        .where((f) => f.outcome != FaultOutcome.recovered)
        .length;

    return Scaffold(
      appBar: AppBar(title: const Text('Diagnostics')),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          children: [
            _Summary(total: all.length, unresolved: unresolved),
            const SizedBox(height: 20),

            // --- what failed ---
            const SectionHeader(title: 'Recorded faults'),
            FilterChips(
              labels: ['All', for (final kind in FaultKind.values) kind.label],
              selectedIndex: _filter == null
                  ? 0
                  : FaultKind.values.indexOf(_filter!) + 1,
              onSelected: (i) => setState(
                () => _filter = i == 0 ? null : FaultKind.values[i - 1],
              ),
            ),
            const SizedBox(height: 12),

            if (shown.isEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: EmptyState(
                    icon: Icons.check_circle_outline,
                    title: 'No ${_filter?.label.toLowerCase()} faults',
                    message:
                        'Nothing of this kind has been recorded in the '
                        'period shown.',
                  ),
                ),
              )
            else
              for (var i = 0; i < shown.length; i++) ...[
                if (i != 0) const SizedBox(height: 10),
                _FaultCard(fault: shown[i]),
              ],
            const SizedBox(height: 24),

            // --- why the room did what it did ---
            SectionHeader(
              title: 'Automatic decisions',
              action: Text(
                'Newest first',
                style: theme.textTheme.bodySmall?.copyWith(color: muted),
              ),
            ),
            Card(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Column(
                  children: ruledList(context, [
                    for (final record in MockData.decisions)
                      _DecisionRow(record: record),
                  ]),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.rule, size: 15, color: muted),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    'Rules are asked in a fixed order — safety, manual, '
                    'timetable, occupancy, vacancy — and the first that '
                    'applies decides. The rule shown is the one that did.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: muted,
                      height: 1.45,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 24),

            SystemFootnote(
              text:
                  'Records come from the ${state.lab.controller} board · '
                  'kept for 30 days',
            ),
          ],
        ),
      ),
    );
  }
}

/// The headline: how many faults, and how many are not finished with.
class _Summary extends StatelessWidget {
  const _Summary({required this.total, required this.unresolved});

  final int total;
  final int unresolved;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = AppTheme.muted(context);
    final clear = unresolved == 0;
    final level = clear ? StatusLevel.normal : StatusLevel.warning;

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: level.surface(context),
                borderRadius: BorderRadius.circular(13),
              ),
              child: Icon(
                clear ? Icons.verified_outlined : Icons.warning_amber_rounded,
                size: 21,
                color: level.color(context),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    clear
                        ? 'Everything recovered'
                        : '$unresolved still affecting the room',
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: level.color(context),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '$total faults recorded in the last 7 days',
                    style: theme.textTheme.bodySmall?.copyWith(color: muted),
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

/// One fault: what failed, what was tried, and what happened instead.
class _FaultCard extends StatelessWidget {
  const _FaultCard({required this.fault});

  final FaultRecord fault;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = AppTheme.muted(context);
    final level = fault.outcome.level;
    final colour = level.color(context);

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: level.surface(context),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Icon(fault.kind.icon, size: 18, color: colour),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(fault.summary, style: theme.textTheme.titleSmall),
                      const SizedBox(height: 2),
                      Text(
                        fault.source,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: muted,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                StatusPill(level: level, text: fault.outcome.label),
              ],
            ),
            const SizedBox(height: 12),

            // The technical line, so the record is worth keeping.
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
              decoration: BoxDecoration(
                color: AppTheme.raised(context),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                fault.detail,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: muted,
                  height: 1.4,
                ),
              ),
            ),

            if (fault.fallback != null) ...[
              const SizedBox(height: 10),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.alt_route, size: 15, color: muted),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      fault.fallback!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: muted,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ],

            const SizedBox(height: 11),
            Divider(height: 1, color: AppTheme.line(context)),
            const SizedBox(height: 9),
            Wrap(
              spacing: 14,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _Meta(icon: Icons.schedule, text: fault.timestamp),
                if (fault.attempts > 0)
                  _Meta(
                    icon: Icons.refresh,
                    text:
                        '${fault.attempts} '
                        '${fault.attempts == 1 ? 'attempt' : 'attempts'}',
                  ),
                if (fault.durationLabel != null)
                  _Meta(
                    icon: Icons.hourglass_empty,
                    text: 'Lasted ${fault.durationLabel}',
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Meta extends StatelessWidget {
  const _Meta({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final muted = AppTheme.muted(context);

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 13, color: muted),
        const SizedBox(width: 6),
        Text(
          text,
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: muted, fontSize: 11.5),
        ),
      ],
    );
  }
}

/// One decision, with the rule that made it.
class _DecisionRow extends StatelessWidget {
  const _DecisionRow({required this.record});

  final DecisionRecord record;

  /// Safety and manual are the two that override everything else, so they
  /// read differently from a routine timetable decision.
  Color _tint(BuildContext context) => switch (record.rule) {
    'Safety' => StatusLevel.critical.color(context),
    'Manual' => StatusLevel.warning.color(context),
    _ => Theme.of(context).colorScheme.primary,
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = AppTheme.muted(context);
    final tint = _tint(context);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SizedBox(
                width: 40,
                child: Text(
                  record.timestamp,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: muted,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              Expanded(
                child: Text(record.device, style: theme.textTheme.titleSmall),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: tint.withValues(alpha: 0.13),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  record.rule,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: tint,
                    fontWeight: FontWeight.w600,
                    fontSize: 11,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                record.outcome,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Padding(
            padding: const EdgeInsets.only(left: 40),
            child: Text(
              record.reason,
              style: theme.textTheme.bodySmall?.copyWith(
                color: muted,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
