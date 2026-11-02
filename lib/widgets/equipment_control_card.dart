import 'package:flutter/material.dart';

import '../models/lab_models.dart';
import '../theme/app_theme.dart';

/// One controllable device: icon, name, state, and switch, with mode and
/// set-point controls revealed beneath.
class EquipmentControlCard extends StatelessWidget {
  const EquipmentControlCard({
    super.key,
    required this.item,
    required this.enabled,
    required this.onToggle,
    required this.onModeChanged,
    this.onSetPointChanged,
  });

  final EquipmentItem item;
  final bool enabled;
  final ValueChanged<bool> onToggle;
  final ValueChanged<bool> onModeChanged;
  final ValueChanged<double>? onSetPointChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final muted = AppTheme.muted(context);
    final active = item.isOn && enabled;
    // Lights are yellow, cooling is blue; a device that is off is grey. Shown
    // whether automatic or manual control is in charge.
    final hue = AppTheme.hue(
      context,
      item.id.contains('light') ? AppHue.yellow : AppHue.blue,
    );

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: item.isOn
                      ? hue.withValues(alpha: 0.16)
                      : AppTheme.chrome(context),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(
                  item.icon,
                  size: 20,
                  color: item.isOn ? hue : muted,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(item.name, style: theme.textTheme.titleSmall),
                    const SizedBox(height: 2),
                    Text(
                      '${item.zone}  ·  ${item.stateLabel}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: active ? scheme.primary : muted,
                        fontWeight: active ? FontWeight.w600 : null,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Switch(value: item.isOn, onChanged: enabled ? onToggle : null),
            ],
          ),
          // Mode control only matters once automatic has handed over; under
          // automatic control the reason label below says what is in charge.
          if (enabled) ...[
            const SizedBox(height: 12),
            _ModeToggle(
              isAutomatic: item.isAutomatic,
              enabled: enabled,
              onChanged: onModeChanged,
            ),
          ] else
            const SizedBox(height: 8),
          if (item.setPoint != null) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Text('Target', style: AppTheme.label(context)),
                Expanded(
                  child: Slider(
                    value: item.setPoint!,
                    min: 18,
                    max: 28,
                    divisions: 20,
                    onChanged: enabled && item.isOn ? onSetPointChanged : null,
                  ),
                ),
                SizedBox(
                  width: 54,
                  child: Text(
                    '${item.setPoint!.toStringAsFixed(1)}°C',
                    textAlign: TextAlign.end,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: enabled && item.isOn ? null : muted,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Compact two-option segmented control for Automatic / Manual.
class _ModeToggle extends StatelessWidget {
  const _ModeToggle({
    required this.isAutomatic,
    required this.enabled,
    required this.onChanged,
  });

  final bool isAutomatic;
  final bool enabled;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: AppTheme.raised(context),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _ModeOption(
            label: 'Auto',
            selected: isAutomatic,
            enabled: enabled,
            onTap: () => onChanged(true),
          ),
          _ModeOption(
            label: 'Manual',
            selected: !isAutomatic,
            enabled: enabled,
            onTap: () => onChanged(false),
          ),
        ],
      ),
    );
  }
}

class _ModeOption extends StatelessWidget {
  const _ModeOption({
    required this.label,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final muted = AppTheme.muted(context);

    return InkWell(
      onTap: enabled ? onTap : null,
      borderRadius: BorderRadius.circular(99),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOut,
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 6),
        decoration: BoxDecoration(
          // The selected half lifts on the accent, as elsewhere in the app.
          color: selected ? scheme.primary : Colors.transparent,
          borderRadius: BorderRadius.circular(99),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 14,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected ? Colors.white : muted,
          ),
        ),
      ),
    );
  }
}
