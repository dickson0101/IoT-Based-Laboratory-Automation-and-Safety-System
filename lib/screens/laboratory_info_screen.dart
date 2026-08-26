import 'package:flutter/material.dart';

import '../data/mock_data.dart';
import '../models/lab_models.dart';
import '../state/lab_state.dart';
import '../theme/app_theme.dart';
import '../widgets/ui_kit.dart';
import 'lab_settings_screen.dart';
import '../widgets/sensor_status_card.dart';

/// Reference page describing the demonstration laboratory.
class LaboratoryInfoScreen extends StatelessWidget {
  const LaboratoryInfoScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = AppTheme.muted(context);
    final lab = LabScope.of(context).lab;

    final state = LabScope.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Laboratory Information'),
        actions: [
          IconButton(
            onPressed: () {
              if (state.canEditLaboratory) {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const LabSettingsScreen(),
                  ),
                );
              } else {
                // Saying who can change it beats a control that does nothing.
                showAppSnackBar(
                  context,
                  'Only an administrator can change these details.',
                );
              }
            },
            tooltip: 'Need to change?',
            icon: const Icon(Icons.edit_outlined),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          children: [
            SectionCard(
              padding: const EdgeInsets.all(16),
              children: [
                Text(lab.name, style: theme.textTheme.headlineSmall),
                const SizedBox(height: 8),
                Text(
                  lab.building,
                  style: theme.textTheme.bodyMedium?.copyWith(color: muted),
                ),
              ],
            ),
            const SizedBox(height: 14),
            _EditPrompt(canEdit: state.canEditLaboratory),
            const SizedBox(height: 22),
            SectionCard(
              title: 'Details',
              children: ruledList(context, [
                DataRow2(label: 'Room number', value: lab.roomNumber),
                DataRow2(
                  label: 'Maximum capacity',
                  value: '${lab.maxCapacity} people',
                ),
                DataRow2(label: 'Controller', value: lab.controller),
                DataRow2(
                  label: 'Last synchronisation',
                  value: MockData.lastSync,
                ),
              ]),
            ),
            const SizedBox(height: 26),
            SectionCard(
              title: 'Installed sensor types',
              children: ruledList(context, [
                for (final sensor in MockData.sensorTypes)
                  DataRow2(label: sensor, value: 'Online'),
              ]),
            ),
            const SizedBox(height: 26),
            const SectionCard(
              title: 'Connection',
              children: [
                DataRow2(
                  label: 'Controller link',
                  value: MockData.connectionStatus,
                  trailing: StatusPill(
                    level: StatusLevel.normal,
                    text: 'Healthy',
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Offers the way to change these details, or names who can.
class _EditPrompt extends StatelessWidget {
  const _EditPrompt({required this.canEdit});

  final bool canEdit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = AppTheme.muted(context);

    return Container(
      decoration: BoxDecoration(
        color: AppTheme.raised(context),
        borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
      ),
      padding: const EdgeInsets.fromLTRB(13, 12, 13, 12),
      child: Row(
        children: [
          Icon(
            canEdit ? Icons.edit_outlined : Icons.lock_outline,
            size: 17,
            color: muted,
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Text(
              canEdit
                  ? 'Need to change something here?'
                  : 'Only an administrator can change these details.',
              style: theme.textTheme.bodySmall?.copyWith(color: muted),
            ),
          ),
          if (canEdit)
            TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const LabSettingsScreen(),
                ),
              ),
              child: const Text('Edit'),
            ),
        ],
      ),
    );
  }
}
