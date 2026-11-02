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
      value ? 'Automatic control is on.' : 'Manual control is on.',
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
              subtitle: '$onCount of ${lab.equipment.length} devices on',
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
                          const SizedBox(height: 6),
                          Text(
                            automaticMaster
                                ? 'Devices switch on and off by themselves.'
                                : 'You control the devices below.',
                            style: theme.textTheme.bodyMedium?.copyWith(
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
                                      'Smoke detected: automatic control '
                                      'paused.',
                                      style: theme.textTheme.bodyMedium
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
                            // A person resets the alarm once they have checked
                            // the room, as with a real fire panel.
                            if (lab.canControl) ...[
                              const SizedBox(height: 10),
                              SizedBox(
                                width: double.infinity,
                                child: OutlinedButton.icon(
                                  onPressed: () {
                                    lab.setSmokeDetected(false);
                                    showAppSnackBar(
                                      context,
                                      'Smoke alarm reset. Automatic control '
                                      'resumed.',
                                    );
                                  },
                                  icon: const Icon(Icons.restart_alt),
                                  label: const Text('Reset alarm'),
                                ),
                              ),
                            ],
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

/// Names the rule that decided a device in one word. The full sentence is
/// behind the info icon, so the list stays short.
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
    final rule = decision.rule;
    final label = switch (rule) {
      DecisionRule.manual => 'Set by hand',
      DecisionRule.smoke => 'Safety stop',
      DecisionRule.unchanged => 'No change',
      _ => 'Auto: ${rule.label}',
    };

    return Padding(
      padding: const EdgeInsets.only(top: 2, bottom: 12),
      child: Tooltip(
        message: decision.reason,
        triggerMode: TooltipTriggerMode.tap,
        showDuration: const Duration(seconds: 6),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: tint.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(99),
              ),
              child: Text(
                label,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: tint,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Icon(
              Icons.info_outline,
              size: 20,
              color: AppTheme.muted(context),
              semanticLabel: 'Why',
            ),
          ],
        ),
      ),
    );
  }
}
