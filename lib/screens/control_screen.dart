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

  /// Devices two to a row; an odd last one spans the full width.
  Widget _tileGrid(
    BuildContext context,
    LabState lab,
    List<EquipmentItem> items,
  ) {
    final rows = <Widget>[];
    for (var i = 0; i < items.length; i += 2) {
      if (i != 0) rows.add(const SizedBox(height: 12));
      final pair = items.skip(i).take(2).toList();
      rows.add(
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var j = 0; j < pair.length; j++) ...[
                if (j != 0) const SizedBox(width: 12),
                Expanded(
                  child: _DeviceTile(
                    item: pair[j],
                    decision: lab.decisionFor(pair[j]),
                    enabled: !lab.automaticMaster,
                    onToggle: (v) => _toggle(context, lab, pair[j], v),
                    onOpen: () => _openDevice(context, pair[j]),
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    }
    return Column(children: rows);
  }

  void _addDevice(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _AddDeviceSheet(),
    );
  }

  /// Mode, set point and the full reason live one tap away, so the tiles
  /// stay short.
  void _openDevice(BuildContext context, EquipmentItem item) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) {
        // Rebuilds from the shared state, so changes show while it is open.
        final lab = LabScope.of(sheetContext);
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                EquipmentControlCard(
                  item: item,
                  enabled: !lab.automaticMaster,
                  onToggle: (value) => _toggle(context, lab, item, value),
                  onModeChanged: (value) =>
                      _changeMode(context, lab, item, value),
                  onSetPointChanged: item.isLight
                      ? null
                      : (value) => lab.setEquipmentSetPoint(item, value),
                ),
                _ReasonRow(decision: lab.decisionFor(item)),
                Text(
                  lab.decisionFor(item).reason,
                  style: Theme.of(sheetContext).textTheme.bodyMedium
                      ?.copyWith(color: AppTheme.muted(sheetContext)),
                ),
                if (item.slot case final slot?) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Wired to output $slot · ${outputSlots[slot]}',
                    style: Theme.of(sheetContext).textTheme.bodySmall
                        ?.copyWith(color: AppTheme.muted(sheetContext)),
                  ),
                ],
                if (lab.canManagePeople) ...[
                  const SizedBox(height: 16),
                  TextButton.icon(
                    onPressed: () async {
                      final confirmed = await showDialog<bool>(
                        context: sheetContext,
                        builder: (dialogContext) => AlertDialog(
                          title: Text('Remove ${item.name}?'),
                          content: const Text(
                            'The app stops controlling it. Unplug its wires '
                            'from the board as well.',
                          ),
                          actions: [
                            TextButton(
                              onPressed: () =>
                                  Navigator.of(dialogContext).pop(false),
                              child: const Text('Cancel'),
                            ),
                            FilledButton(
                              onPressed: () =>
                                  Navigator.of(dialogContext).pop(true),
                              child: const Text('Remove'),
                            ),
                          ],
                        ),
                      );
                      if (confirmed != true || !sheetContext.mounted) return;
                      Navigator.of(sheetContext).pop();
                      lab.removeEquipment(item);
                      showAppSnackBar(context, '${item.name} removed.');
                    },
                    icon: const Icon(Icons.delete_outline),
                    label: const Text('Remove device'),
                  ),
                ],
              ],
            ),
          ),
        );
      },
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
                  const SizedBox(height: 24),
                  Text('Lighting', style: theme.textTheme.titleMedium),
                  const SizedBox(height: 12),
                  _tileGrid(context, lab, [
                    for (final item in lab.equipment.where((e) => e.isLight))
                      item,
                  ]),
                  const SizedBox(height: 24),
                  Text('Cooling', style: theme.textTheme.titleMedium),
                  const SizedBox(height: 12),
                  _tileGrid(context, lab, [
                    for (final item in lab.equipment.where((e) => !e.isLight))
                      item,
                  ]),
                  // Wiring a new device is an administrator's job.
                  if (lab.canManagePeople) ...[
                    const SizedBox(height: 24),
                    OutlinedButton.icon(
                      onPressed: lab.freeSlots.isEmpty
                          ? null
                          : () => _addDevice(context),
                      icon: const Icon(Icons.add),
                      label: Text(
                        lab.freeSlots.isEmpty
                            ? 'All outputs in use'
                            : 'Add device',
                      ),
                    ),
                  ],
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

/// One device as a square-ish card. It fills with the accent colour while the
/// device is on, so the state reads from across the room.
class _DeviceTile extends StatelessWidget {
  const _DeviceTile({
    required this.item,
    required this.decision,
    required this.enabled,
    required this.onToggle,
    required this.onOpen,
  });

  final EquipmentItem item;
  final Decision decision;

  /// False while automatic control owns the room.
  final bool enabled;
  final ValueChanged<bool> onToggle;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final on = item.isOn;
    final foreground = on ? scheme.onPrimary : scheme.onSurface;
    final soft = on
        ? scheme.onPrimary.withValues(alpha: 0.85)
        : AppTheme.muted(context);
    final rule = decision.rule;
    final ruleLabel = switch (rule) {
      DecisionRule.manual => 'Set by hand',
      DecisionRule.smoke => 'Safety stop',
      DecisionRule.unchanged => 'No change',
      _ => 'Auto: ${rule.label}',
    };

    return Material(
      color: on ? scheme.primary : scheme.surface,
      borderRadius: BorderRadius.circular(AppTheme.radius),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 8, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: on
                          ? Colors.white.withValues(alpha: 0.25)
                          : AppTheme.raised(context),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(item.icon, size: 21, color: foreground),
                  ),
                  const Spacer(),
                  Switch(
                    value: on,
                    onChanged: enabled ? onToggle : null,
                    // The tile is already the accent colour when on, so the
                    // track lightens instead of disappearing into it.
                    activeTrackColor: Colors.white.withValues(alpha: 0.35),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                item.name,
                style: theme.textTheme.titleSmall?.copyWith(color: foreground),
              ),
              const SizedBox(height: 2),
              Text(
                '${item.stateLabel} · ${item.modeLabel}',
                style: theme.textTheme.bodySmall?.copyWith(color: soft),
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: on
                      ? Colors.white.withValues(alpha: 0.2)
                      : AppTheme.raised(context),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  ruleLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: foreground,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Registers a device that has just been wired to a free output.
///
/// Only free slots are offered, so two devices can never share an output and
/// nobody can type a GPIO number the controller needs for something else.
class _AddDeviceSheet extends StatefulWidget {
  const _AddDeviceSheet();

  @override
  State<_AddDeviceSheet> createState() => _AddDeviceSheetState();
}

class _AddDeviceSheetState extends State<_AddDeviceSheet> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _zone = TextEditingController();
  DeviceKind _kind = DeviceKind.light;
  int? _slot;

  @override
  void dispose() {
    _name.dispose();
    _zone.dispose();
    super.dispose();
  }

  void _save(LabState lab) {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final item = lab.addEquipment(
      name: _name.text.trim(),
      kind: _kind,
      zone: _zone.text.trim().isEmpty ? 'Whole room' : _zone.text.trim(),
      slot: _slot!,
    );
    Navigator.of(context).pop();
    showAppSnackBar(context, '${item.name} added on output ${item.slot}.');
  }

  @override
  Widget build(BuildContext context) {
    final lab = LabScope.of(context);
    final theme = Theme.of(context);
    final free = lab.freeSlots;
    _slot ??= free.isEmpty ? null : free.first;

    return Padding(
      // Lift the form above the keyboard.
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Add device', style: theme.textTheme.titleMedium),
                const SizedBox(height: 4),
                Text(
                  'Wire the device to a free output first, then register it '
                  'here. The controller picks it up without a new program.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: AppTheme.muted(context),
                  ),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _name,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'Name',
                    hintText: 'Rear-zone lighting',
                  ),
                  validator: (v) => (v ?? '').trim().isEmpty
                      ? 'Give the device a name.'
                      : null,
                ),
                const SizedBox(height: 12),
                SegmentedButton<DeviceKind>(
                  segments: [
                    for (final kind in DeviceKind.values)
                      ButtonSegment(
                        value: kind,
                        icon: Icon(kind.icon),
                        label: Text(kind.label),
                      ),
                  ],
                  selected: {_kind},
                  onSelectionChanged: (s) => setState(() => _kind = s.first),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _zone,
                  textInputAction: TextInputAction.done,
                  decoration: const InputDecoration(
                    labelText: 'Zone',
                    hintText: 'Rear of lab',
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<int>(
                  initialValue: _slot,
                  decoration: const InputDecoration(
                    labelText: 'Wired to output',
                  ),
                  items: [
                    for (final slot in free)
                      DropdownMenuItem(
                        value: slot,
                        child: Text('Output $slot · ${outputSlots[slot]}'),
                      ),
                  ],
                  onChanged: (v) => setState(() => _slot = v),
                  validator: (v) => v == null ? 'Pick a free output.' : null,
                ),
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: () => _save(lab),
                  child: const Text('Add device'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
