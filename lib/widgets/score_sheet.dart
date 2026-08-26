import 'package:flutter/material.dart';

import '../logic/environment_score.dart';
import '../models/lab_models.dart';
import '../theme/app_theme.dart';
import 'sensor_status_card.dart';
import 'ui_kit.dart';

/// How the environment score was reached.
///
/// A single number is only trustworthy if its working is visible, so this
/// lists every factor, what it read, and what it cost.
class ScoreSheet extends StatelessWidget {
  const ScoreSheet({super.key, required this.score});

  final EnvironmentScore score;

  static Future<void> show(BuildContext context, EnvironmentScore score) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => ScoreSheet(score: score),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = AppTheme.muted(context);
    final colour = score.level.color(context);

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Environment score', style: theme.textTheme.titleLarge),
            const SizedBox(height: 6),
            Text(
              'One figure for how good the room is to work in right now.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: muted,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 20),

            // The result, with its grade.
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 18),
              decoration: BoxDecoration(
                color: AppTheme.raised(context),
                borderRadius: BorderRadius.circular(AppTheme.radius),
              ),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${score.value}',
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontSize: 46,
                          height: 1,
                          color: colour,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(top: 8, left: 3),
                        child: Text(
                          '/100',
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: muted,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  StatusPill(level: score.level, text: score.label),
                ],
              ),
            ),
            const SizedBox(height: 22),

            const SectionHeader(title: 'How it is worked out'),
            Card(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Column(
                  children: ruledList(context, [
                    for (final factor in score.factors)
                      _FactorRow(factor: factor),
                  ]),
                ),
              ),
            ),
            const SizedBox(height: 16),

            Container(
              decoration: BoxDecoration(
                color: AppTheme.raised(context),
                borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
              ),
              padding: const EdgeInsets.fromLTRB(13, 12, 13, 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.info_outline, size: 17, color: muted),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Text(
                      'Every reading starts at 100 and loses points for being '
                      'outside its comfortable band. Nothing earns points '
                      'back, because a room cannot be better than fine. Smoke '
                      'is different: it caps the score at 10, since a room '
                      'with smoke in it is unsafe whatever else is true.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: muted,
                        height: 1.5,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 22),

            SectionCard(
              title: 'Grades',
              children: ruledList(context, const [
                DataRow2(label: '90 - 100', value: 'Excellent'),
                DataRow2(label: '80 - 89', value: 'Good'),
                DataRow2(label: '55 - 79', value: 'Fair'),
                DataRow2(label: '30 - 54', value: 'Poor'),
                DataRow2(label: 'Below 30', value: 'Unsafe'),
              ]),
            ),
            const SizedBox(height: 22),

            SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                onPressed: () => Navigator.of(context).maybePop(),
                child: const Text('Close'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One factor: what it read, and what it cost.
class _FactorRow extends StatelessWidget {
  const _FactorRow({required this.factor});

  final ScoreFactor factor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = AppTheme.muted(context);
    final ideal = factor.isIdeal;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 13),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            ideal ? Icons.check_circle_outline : Icons.remove_circle_outline,
            size: 17,
            color: ideal
                ? StatusLevel.normal.color(context)
                : StatusLevel.warning.color(context),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        factor.label,
                        style: theme.textTheme.titleSmall,
                      ),
                    ),
                    Text(
                      factor.reading,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  factor.note,
                  style: theme.textTheme.bodySmall?.copyWith(color: muted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          SizedBox(
            width: 44,
            child: Text(
              ideal
                  ? '—'
                  : factor.penalty >= 100
                  ? 'cap'
                  : '-${factor.penalty}',
              textAlign: TextAlign.end,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
                color: ideal ? muted : StatusLevel.warning.color(context),
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
