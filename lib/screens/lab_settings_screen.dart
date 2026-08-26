import 'package:flutter/material.dart';

import '../state/lab_state.dart';
import '../theme/app_theme.dart';
import '../widgets/ui_kit.dart';

/// Edit the laboratory's own details.
///
/// Only what an administrator can genuinely change is a field. Capacity is
/// fixed by what the occupancy sensor covers, and one controller board is in
/// scope for this project, so both are shown as facts rather than offered as
/// preferences the app cannot honour.
class LabSettingsScreen extends StatefulWidget {
  const LabSettingsScreen({super.key});

  @override
  State<LabSettingsScreen> createState() => _LabSettingsScreenState();
}

class _LabSettingsScreenState extends State<LabSettingsScreen> {
  final _formKey = GlobalKey<FormState>();

  late final LabState _state = LabScope.of(context);
  late final TextEditingController _name = TextEditingController(
    text: _state.lab.name,
  );
  late final TextEditingController _building = TextEditingController(
    text: _state.lab.building,
  );
  late final TextEditingController _room = TextEditingController(
    text: _state.lab.roomNumber,
  );

  @override
  void dispose() {
    _name.dispose();
    _building.dispose();
    _room.dispose();
    super.dispose();
  }

  void _save() {
    if (!(_formKey.currentState?.validate() ?? false)) return;

    _state.saveLabProfile(
      name: _name.text.trim(),
      building: _building.text.trim(),
      roomNumber: _room.text.trim(),
    );

    showAppSnackBar(context, 'Laboratory details saved.');
    Navigator.of(context).maybePop();
  }

  String? _required(String? value, String field) =>
      (value?.trim().isEmpty ?? true) ? 'Enter the $field.' : null;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = AppTheme.muted(context);
    final lab = _state.lab;

    // A viewer or technician can read this page but not change it.
    if (!_state.canEditLaboratory) {
      return Scaffold(
        appBar: AppBar(title: const Text('Laboratory Settings')),
        body: SafeArea(
          top: false,
          child: PermissionNotice(
            message:
                'Only an administrator can change the laboratory details. '
                'Ask one of them if something here is wrong.',
            role: _state.currentUser.role,
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Laboratory Settings')),
      body: SafeArea(
        top: false,
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
            children: [
              Text(
                'These details name the room this installation is monitoring. '
                'They appear on the dashboard, in alerts, and in reports.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: muted,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 20),
              _Field(
                label: 'Laboratory name',
                controller: _name,
                hint: 'e.g. Engineering Lab B-03',
                validator: (v) => _required(v, 'laboratory name'),
                textCapitalization: TextCapitalization.words,
              ),
              const SizedBox(height: 16),
              _Field(
                label: 'Building and level',
                controller: _building,
                hint: 'e.g. Block B, Level 3',
                validator: (v) => _required(v, 'building'),
                textCapitalization: TextCapitalization.words,
              ),
              const SizedBox(height: 16),
              _Field(
                label: 'Room number',
                controller: _room,
                hint: 'e.g. B-03',
                validator: (v) => _required(v, 'room number'),
              ),
              const SizedBox(height: 24),

              SectionCard(
                title: 'Fixed by the hardware',
                children: ruledList(context, [
                  DataRow2(
                    label: 'Seating capacity',
                    value: '${lab.maxCapacity} people',
                  ),
                  DataRow2(label: 'Controller board', value: lab.controller),
                ]),
              ),
              const SizedBox(height: 10),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.lock_outline, size: 15, color: muted),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      'Capacity is set by what the occupancy sensor covers, '
                      'and this project installs one controller board. '
                      'Changing either means changing the hardware.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: muted,
                        height: 1.45,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 26),

              FilledButton(onPressed: _save, child: const Text('Save changes')),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: () => Navigator.of(context).maybePop(),
                child: const Text('Cancel'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A labelled text field, with the label above rather than floating, so it
/// cannot clip against the field edge.
class _Field extends StatelessWidget {
  const _Field({
    required this.label,
    required this.controller,
    required this.hint,
    this.validator,
    this.textCapitalization = TextCapitalization.none,
  });

  final String label;
  final TextEditingController controller;
  final String hint;
  final String? Function(String?)? validator;
  final TextCapitalization textCapitalization;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: AppTheme.label(context)),
        const SizedBox(height: 6),
        TextFormField(
          controller: controller,
          validator: validator,
          textCapitalization: textCapitalization,
          decoration: InputDecoration(hintText: hint),
        ),
      ],
    );
  }
}
