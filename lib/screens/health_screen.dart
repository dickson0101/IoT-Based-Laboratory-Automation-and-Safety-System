import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../logic/lab_time.dart';
import '../models/lab_models.dart';
import '../models/lab_records.dart';
import '../state/lab_state.dart';
import '../widgets/action_feedback.dart';
import '../widgets/status_pill.dart';
import '../widgets/ui_kit.dart';

/// What needs repair: found by the board or reported by people.
class HealthScreen extends StatelessWidget {
  const HealthScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final lab = LabScope.of(context);
    final items = [
      ...lab.openHealth,
      for (final item in lab.health)
        if (!item.open) item,
    ];

    return Scaffold(
      appBar: AppBar(title: const Text('Equipment health')),
      body: SafeArea(
        top: false,
        child: items.isEmpty
            ? const EmptyState(
                icon: Icons.build_circle_outlined,
                title: 'Nothing to repair',
                message: 'Problems found or reported are listed here.',
              )
            : ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                itemCount: items.length,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (_, index) => _HealthCard(
                  key: ValueKey(items[index].id),
                  item: items[index],
                ),
              ),
      ),
    );
  }
}

class _HealthCard extends StatelessWidget {
  const _HealthCard({super.key, required this.item});

  final HealthItem item;

  Future<void> _showPhoto(BuildContext context, LabState lab) async {
    final messenger = ScaffoldMessenger.of(context);
    Uint8List? png;
    try {
      png = await lab.backend?.loadProblemPhoto(item.id);
    } catch (error) {
      debugPrint('Problem photo not loaded: $error');
    }
    if (!context.mounted) return;
    if (png == null) {
      showMessage(messenger, 'Could not load the photo.');
      return;
    }
    final bytes = png;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Image.memory(bytes, semanticLabel: 'Photo of the problem'),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final lab = LabScope.of(context);
    final who = item.fromBoard
        ? 'Found by the board'
        : item.byName ?? 'Someone';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    item.location,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
                const SizedBox(width: 8),
                StatusPill(
                  level: item.open ? StatusLevel.warning : StatusLevel.normal,
                  text: item.open ? 'Open' : 'Fixed',
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(item.note),
            const SizedBox(height: 4),
            Hint('$who, ${LabTime.stamp(item.createdAt, lab.now)}'),
            if (!item.open && item.fixedBy != null)
              Hint('Fixed by ${item.fixedBy}'),
            Wrap(
              children: [
                if (item.hasPhoto)
                  TextButton(
                    onPressed: () => _showPhoto(context, lab),
                    child: const Text('See photo'),
                  ),
                if (item.open && lab.isStaff)
                  TextButton(
                    onPressed: () => runAction(
                      context,
                      lab.markFixed(item),
                      done: 'Marked as fixed.',
                    ),
                    child: const Text('Mark fixed'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
