import 'package:flutter/material.dart';

import '../models/lab_models.dart';
import '../models/lab_status.dart';
import '../state/lab_state.dart';
import '../theme/app_theme.dart';
import '../widgets/action_feedback.dart';
import '../widgets/ui_kit.dart';

/// Lights and cooling, as the board reports them.
///
/// A switch only sends a request. It moves when the board says it has
/// switched, so the app can never show a state the room is not in.
class DevicesScreen extends StatelessWidget {
  const DevicesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final lab = LabScope.of(context);
    final devices = lab.devices;
    final slots = lab.status?.slots ?? const <int, SlotStatus>{};
    final known = lab.online && lab.status?.safety != null;
    final manual = devices.any((d) => slots[d.slot]?.manual ?? false);

    final explanation = !known
        ? 'The board is offline. Devices cannot be switched from here.'
        : lab.safety!.isAlarm
        ? 'Alarm: cooling stays off until the room is checked. Lights can '
              'still be switched.'
        : manual
        ? 'Switched by hand. They return to automatic after the room has '
              'been empty for ${lab.settings.vacancyMinutes} minutes.'
        : 'Automatic: lights come on when someone is in. Cooling runs only '
              'for a class or booking, and starts before it.';

    return Scaffold(
      appBar: AppBar(title: const Text('Lights and cooling')),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            Text(
              explanation,
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(color: AppTheme.muted(context)),
            ),
            const SizedBox(height: 16),
            if (devices.isEmpty)
              const EmptyState(
                icon: Icons.power_outlined,
                title: 'No devices',
                message: 'They appear once the board reports them.',
              )
            else
              Card(
                child: Column(
                  children: ruledList(context, [
                    for (final device in devices)
                      _DeviceRow(
                        device: device,
                        slot: known ? slots[device.slot] : null,
                      ),
                  ]),
                ),
              ),
            if (lab.isStaff && known && manual) ...[
              const SizedBox(height: 20),
              OutlinedButton.icon(
                onPressed: lab.commandState('allAuto') == CommandState.waiting
                    ? null
                    : () => runAction(context, lab.setAllAutomatic()),
                icon: const Icon(Icons.autorenew),
                label: const Text('All back to automatic'),
              ),
            ],
            if (!lab.isStaff) ...[
              const SizedBox(height: 16),
              const Hint(
                'Only staff can switch from the app. The buttons on the lab '
                'panel work for anyone in the room.',
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _DeviceRow extends StatelessWidget {
  const _DeviceRow({required this.device, required this.slot});

  final EquipmentItem device;

  /// Null while the board's state is unknown.
  final SlotStatus? slot;

  @override
  Widget build(BuildContext context) {
    final lab = LabScope.of(context);
    final theme = Theme.of(context);
    final key = 'slot${device.slot}';
    final request = lab.commandState(key);
    final state = slot;
    final on = state?.on ?? false;
    final muted = AppTheme.muted(context);

    final detail = switch (request) {
      CommandState.waiting => 'Waiting for the board',
      _ when state == null => 'State unknown',
      _ => '${on ? 'On' : 'Off'}, ${state.reason.plain}',
    };
    final problem = switch (request) {
      CommandState.refused => 'The board refused the last request.',
      CommandState.noAnswer => 'The board did not answer.',
      _ => null,
    };
    final heldOff = !device.isLight && (lab.safety?.isAlarm ?? false);
    final canSwitch =
        lab.isStaff &&
        state != null &&
        !heldOff &&
        request != CommandState.waiting;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                device.kind.icon,
                color: on ? theme.colorScheme.primary : muted,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(device.name, style: theme.textTheme.titleSmall),
                    Hint(detail),
                    if (problem != null)
                      Hint(problem, color: theme.colorScheme.error),
                  ],
                ),
              ),
              if (lab.isStaff)
                Semantics(
                  label: device.name,
                  child: Switch(
                    value: on,
                    onChanged: canSwitch
                        ? (value) => runAction(
                            context,
                            lab.switchSlot(device.slot, on: value),
                          )
                        : null,
                  ),
                ),
            ],
          ),
          if (canSwitch && state.manual)
            Padding(
              padding: const EdgeInsets.only(left: 26),
              child: TextButton(
                onPressed: () =>
                    runAction(context, lab.setSlotAutomatic(device.slot)),
                child: const Text('Back to automatic'),
              ),
            ),
        ],
      ),
    );
  }
}
