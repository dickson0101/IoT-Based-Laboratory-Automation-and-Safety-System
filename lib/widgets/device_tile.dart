import 'package:flutter/material.dart';

import '../models/lab_models.dart';
import '../theme/app_theme.dart';

/// One device as a grid tile: icon, name, zone, and a switch.
///
/// An off device dims rather than disappearing, so the room's full inventory
/// stays visible — knowing the exhaust fan is off matters as much as knowing
/// the lights are on.
class DeviceTile extends StatelessWidget {
  const DeviceTile({
    super.key,
    required this.item,
    required this.enabled,
    required this.onToggle,
    this.onTap,
    this.stateLine,
  });

  final EquipmentItem item;

  /// Whether this account may operate the device at all.
  final bool enabled;

  final ValueChanged<bool> onToggle;
  final VoidCallback? onTap;

  /// Overrides the second line, e.g. to show a set point instead of a zone.
  final String? stateLine;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final muted = AppTheme.muted(context);
    final on = item.isOn;

    return Material(
      color: scheme.surface,
      borderRadius: BorderRadius.circular(AppTheme.radius),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(13, 12, 11, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: on
                          ? scheme.primary.withValues(alpha: 0.14)
                          : AppTheme.raised(context),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      item.icon,
                      size: 19,
                      color: on ? scheme.primary : muted,
                    ),
                  ),
                  const Spacer(),
                  // Scaled down so a switch fits a tile without dominating it.
                  Transform.scale(
                    scale: 0.78,
                    alignment: Alignment.topRight,
                    child: Switch(
                      value: on,
                      onChanged: enabled ? onToggle : null,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                item.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleSmall?.copyWith(
                  color: on ? null : muted,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                stateLine ?? '${item.zone} · ${item.stateLabel}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: on ? scheme.primary : muted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
