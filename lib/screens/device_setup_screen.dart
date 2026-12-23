import 'package:flutter/material.dart';

import '../models/lab_models.dart';
import '../state/lab_state.dart';
import '../widgets/action_feedback.dart';
import '../widgets/ui_kit.dart';

/// Where an administrator names the devices and registers a newly wired one.
class DeviceSetupScreen extends StatelessWidget {
  const DeviceSetupScreen({super.key});

  void _edit(BuildContext context, {EquipmentItem? device}) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _DeviceSheet(device: device),
    );
  }

  @override
  Widget build(BuildContext context) {
    final lab = LabScope.of(context);
    final devices = lab.devices;

    return Scaffold(
      appBar: AppBar(title: const Text('Devices')),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: [
            SectionCard(
              children: devices.isEmpty
                  ? const [
                      Padding(
                        padding: EdgeInsets.symmetric(vertical: 16),
                        child: Text('No devices yet.'),
                      ),
                    ]
                  : ruledList(context, [
                      for (final device in devices)
                        InkWell(
                          onTap: () => _edit(context, device: device),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            child: Row(
                              children: [
                                Icon(device.kind.icon),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        device.name,
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleSmall,
                                      ),
                                      Hint(
                                        'Output ${device.slot}, '
                                        '${outputSlots[device.slot]}',
                                      ),
                                    ],
                                  ),
                                ),
                                const Icon(Icons.edit_outlined),
                              ],
                            ),
                          ),
                        ),
                    ]),
            ),
            const SizedBox(height: 20),
            OutlinedButton.icon(
              onPressed: lab.freeSlots.isEmpty ? null : () => _edit(context),
              icon: const Icon(Icons.add),
              label: Text(
                lab.freeSlots.isEmpty ? 'All outputs in use' : 'Add device',
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DeviceSheet extends StatefulWidget {
  const _DeviceSheet({this.device});

  final EquipmentItem? device;

  @override
  State<_DeviceSheet> createState() => _DeviceSheetState();
}

class _DeviceSheetState extends State<_DeviceSheet> {
  late final _name = TextEditingController(text: widget.device?.name);
  late final _zone = TextEditingController(text: widget.device?.zone);
  late DeviceKind _kind = widget.device?.kind ?? DeviceKind.light;
  int? _slot;
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _zone.dispose();
    super.dispose();
  }

  Future<void> _run(Future<String?> Function() save) async {
    final navigator = Navigator.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    final error = await save();
    if (!mounted) return;
    if (error == null) {
      navigator.pop();
    } else {
      setState(() {
        _busy = false;
        _error = error;
      });
    }
  }

  Future<String?> _save(LabState lab) async {
    final name = _name.text.trim();
    final slot = _slot;
    if (name.isEmpty) return 'Give the device a name.';
    if (slot == null) return 'Pick a free output.';
    final existing = widget.device;
    return lab.saveDevice(
      existing?.copyWith(name: name, zone: _zone.text.trim(), kind: _kind) ??
          EquipmentItem(
            id: 'slot-$slot-${DateTime.now().millisecondsSinceEpoch}',
            name: name,
            kind: _kind,
            slot: slot,
            zone: _zone.text.trim(),
          ),
    );
  }

  Future<void> _remove(LabState lab, EquipmentItem device) async {
    final yes = await confirmAction(
      context,
      title: 'Remove ${device.name}?',
      message:
          'The board switches that output off and stops using it. Unplug '
          'its wires as well, with the power off.',
      action: 'Remove',
    );
    if (yes && mounted) await _run(() => lab.removeDevice(device));
  }

  @override
  Widget build(BuildContext context) {
    final lab = LabScope.of(context);
    final existing = widget.device;
    final free = lab.freeSlots;
    _slot ??= existing?.slot ?? (free.isEmpty ? null : free.first);

    return SheetBody(
      title: existing == null ? 'Add device' : 'Edit device',
      children: [
        TextField(
          controller: _name,
          maxLength: 15,
          decoration: const InputDecoration(
            labelText: 'Name',
            hintText: 'e.g. Front',
            helperText: 'English shows on the lab screen.',
          ),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<DeviceKind>(
          initialValue: _kind,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'What it is'),
          items: [
            for (final kind in DeviceKind.values)
              DropdownMenuItem(value: kind, child: Text(kind.label)),
          ],
          onChanged: (kind) => setState(() => _kind = kind ?? _kind),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _zone,
          decoration: const InputDecoration(labelText: 'Where (optional)'),
        ),
        const SizedBox(height: 12),
        if (existing != null)
          Hint('Output ${existing.slot}, ${outputSlots[existing.slot]}')
        else
          DropdownButtonFormField<int>(
            initialValue: _slot,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Wired to output'),
            items: [
              for (final slot in {...free, ?_slot})
                DropdownMenuItem(
                  value: slot,
                  child: Text('Output $slot, ${outputSlots[slot]}'),
                ),
            ],
            onChanged: (slot) => setState(() => _slot = slot),
          ),
        if (_error case final error?) ...[
          const SizedBox(height: 10),
          Hint(error, color: Theme.of(context).colorScheme.error),
        ],
        const SizedBox(height: 20),
        FilledButton(
          onPressed: _busy ? null : () => _run(() => _save(lab)),
          child: const Text('Save'),
        ),
        if (existing != null)
          TextButton(
            onPressed: _busy ? null : () => _remove(lab, existing),
            child: const Text('Remove device'),
          ),
      ],
    );
  }
}
