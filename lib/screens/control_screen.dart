import 'package:flutter/material.dart';

import '../logic/decision_engine.dart';
import '../models/lab_models.dart';
import '../state/lab_state.dart';
import '../theme/app_theme.dart';
import '../widgets/equipment_control_card.dart';
import '../widgets/ui_kit.dart';

/// Manual override for room lighting and cooling.
///
/// Every device shows which rule decided its current state and why, so an
/// administrator never has to guess why something is on or off.
class ControlScreen extends StatelessWidget {
  const ControlScreen({super.key});

  void _toggle(BuildContext context, LabState lab, EquipmentItem item, bool v) {
    lab.setEquipmentOn(item, v);
    showAppSnackBar(context, '${item.name} turned ${v ? 'on' : 'off'}.');
  }

  void _changeMode(
    BuildContext context,
    LabState lab,
    EquipmentItem item,
    bool automatic,
  ) {
    lab.setEquipmentAutomatic(item, automatic);
    showAppSnackBar(
      context,
      '${item.name} set to ${automatic ? 'automatic' : 'manual'} mode.',
    );
  }

  void _toggleMaster(BuildContext context, LabState lab, bool value) {
    lab.setAutomaticMaster(value);
    showAppSnackBar(
      context,
      value
          ? 'Automatic control resumed. Equipment follows occupancy and the '
                'timetable.'
          : 'Manual override active. Automatic control is paused.',
    );
  }

  /// One device card, with the rule that decided it printed underneath.
  Widget _device(BuildContext context, LabState lab, EquipmentItem item) {
    final decision = lab.decisionFor(item);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        EquipmentControlCard(
          item: item,
          enabled: !lab.automaticMaster,
          onToggle: (value) => _toggle(context, lab, item, value),
          onModeChanged: (value) => _changeMode(context, lab, item, value),
          onSetPointChanged: item.id.contains('light')
              ? null
              : (value) => lab.setEquipmentSetPoint(item, value),
        ),
        _ReasonRow(decision: decision),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final lab = LabScope.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final muted = AppTheme.muted(context);
    final automaticMaster = lab.automaticMaster;

    final onCount = lab.equipmentOnCount;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            PageHeading(
              title: 'Control',
              subtitle:
                  '${lab.equipment.length} devices · $onCount on · '
                  '${automaticMaster ? 'Auto' : 'Manual'} mode',
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                children: [
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                width: 34,
                                height: 34,
                                decoration: BoxDecoration(
                                  color: automaticMaster
                                      ? scheme.primary.withValues(alpha: 0.12)
                                      : AppTheme.chrome(context),
                                  borderRadius: BorderRadius.circular(11),
                                ),
                                child: Icon(
                                  Icons.auto_mode,
                                  size: 18,
                                  color: automaticMaster
                                      ? scheme.primary
                                      : muted,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  'Automatic control',
                                  style: theme.textTheme.titleSmall,
                                ),
                              ),
                              Switch(
                                value: automaticMaster,
                                onChanged: (v) =>
                                    _toggleMaster(context, lab, v),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Text(
                            automaticMaster
                                ? 'Lighting and cooling follow room occupancy and '
                                      'the class timetable. Turn this off to take '
                                      'manual control.'
                                : 'Manual override is active. Devices stay as you '
                                      'set them until automatic control resumes.',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: muted,
                            ),
                          ),
                          if (lab.smokeDetected) ...[
                            const SizedBox(height: 12),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: StatusLevel.critical.surface(context),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.warning_amber_rounded,
                                    size: 18,
                                    color: StatusLevel.critical.color(context),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      'Smoke alert active. Automatic control is '
                                      'suspended until it is cleared.',
                                      style: theme.textTheme.bodySmall
                                          ?.copyWith(
                                            color: StatusLevel.critical.color(
                                              context,
                                            ),
                                          ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  SectionCard(
                    title: 'Lighting',
                    children: ruledList(context, [
                      for (final item in lab.equipment.where(
                        (e) => e.id.contains('light'),
                      ))
                        _device(context, lab, item),
                    ]),
                  ),
                  const SizedBox(height: 20),
                  SectionCard(
                    title: 'Cooling',
                    children: ruledList(context, [
                      for (final item in lab.equipment.where(
                        (e) => !e.id.contains('light'),
                      ))
                        _device(context, lab, item),
                    ]),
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

/// Prints the rule that decided a device, and the sentence explaining it.
class _ReasonRow extends StatelessWidget {
  const _ReasonRow({required this.decision});

  final Decision decision;

  Color _tint(BuildContext context) => switch (decision.rule) {
    DecisionRule.smoke => StatusLevel.critical.color(context),
    DecisionRule.manual => StatusLevel.warning.color(context),
    _ => Theme.of(context).colorScheme.primary,
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tint = _tint(context);
    final order = decision.rule.order;

    return Padding(
      padding: const EdgeInsets.only(top: 2, bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: BoxDecoration(
              color: tint.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(5),
            ),
            child: Text(
              order == 0
                  ? decision.rule.label
                  : '$order ${decision.rule.label}',
              style: theme.textTheme.labelSmall?.copyWith(
                color: tint,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              decision.reason,
              style: theme.textTheme.bodySmall?.copyWith(
                color: AppTheme.muted(context),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
