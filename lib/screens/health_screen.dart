import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../logic/lab_time.dart';
import '../models/lab_models.dart';
import '../models/lab_records.dart';
import '../state/lab_state.dart';
import '../theme/app_theme.dart';
import '../widgets/action_feedback.dart';
import '../widgets/status_pill.dart';
import '../widgets/ui_kit.dart';
import 'report_problem_screen.dart';

/// What needs repair: found by the board or reported by people. Open ones
/// first; fixed ones are grouped by place, so many records stay readable.
class HealthScreen extends StatefulWidget {
  const HealthScreen({super.key});

  @override
  State<HealthScreen> createState() => _HealthScreenState();
}

enum _Show { open, fixed }

enum _From {
  all('All'),
  people('Reported'),
  board('By the board'),
  demo('Demo');

  const _From(this.label);
  final String label;
}

bool _isDemo(HealthItem item) =>
    item.id.startsWith('demo-') || item.note.startsWith('Demo:');

class _HealthScreenState extends State<HealthScreen> {
  _Show? _show;
  _From _from = _From.all;
  bool _older = false;

  bool _matches(HealthItem item) => switch (_from) {
    _From.all => true,
    _From.people => !item.fromBoard && !_isDemo(item),
    _From.board => item.fromBoard && !_isDemo(item),
    _From.demo => _isDemo(item),
  };

  @override
  Widget build(BuildContext context) {
    final lab = LabScope.of(context);
    final theme = Theme.of(context);
    final open = [
      for (final i in lab.openHealth)
        if (_matches(i)) i,
    ];
    final allFixed = [
      for (final i in lab.health)
        if (!i.open && _matches(i)) i,
    ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final monthAgo = lab.now.subtract(const Duration(days: 30));
    final fixed = _older
        ? allFixed
        : [
            for (final i in allFixed)
              if (i.createdAt.isAfter(monthAgo)) i,
          ];
    final hidden = allFixed.length - fixed.length;
    // Open first when there is any; otherwise the fixed ones.
    final show = _show ?? (lab.openHealth.isEmpty ? _Show.fixed : _Show.open);

    // Fixed ones by place: "DHT11" six times is one group.
    final groups = <String, List<HealthItem>>{};
    for (final i in fixed) {
      (groups[i.location.trim().isEmpty ? 'Other' : i.location.trim()] ??= [])
          .add(i);
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Equipment health'),
        actions: [
          // A technician who finds something wrong writes it down here.
          IconButton(
            tooltip: 'Add a problem',
            icon: const Icon(Icons.add),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const ReportProblemScreen(),
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: lab.health.isEmpty
            ? const EmptyState(
                icon: Icons.build_circle_outlined,
                title: 'Nothing to repair',
                message: 'Problems found or reported are listed here.',
              )
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: _CountTile(
                          label: 'Open',
                          count: lab.openHealth.length,
                          color: const Color(0xFFB26A00),
                          icon: Icons.build_circle_outlined,
                          chosen: show == _Show.open,
                          onTap: () => setState(() => _show = _Show.open),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _CountTile(
                          label: 'Fixed',
                          count: lab.health.where((i) => !i.open).length,
                          color: const Color(0xFF1F9D55),
                          icon: Icons.check_circle_outline,
                          chosen: show == _Show.fixed,
                          onTap: () => setState(() => _show = _Show.fixed),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final f in _From.values) ...[
                          ChoiceChip(
                            label: Text(f.label),
                            selected: _from == f,
                            showCheckmark: false,
                            onSelected: (_) => setState(() => _from = f),
                          ),
                          const SizedBox(width: 8),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (show == _Show.open) ...[
                    if (open.isEmpty)
                      const _Empty('Nothing open here. All fixed.'),
                    for (final item in open) ...[
                      _HealthCard(key: ValueKey(item.id), item: item),
                      const SizedBox(height: 10),
                    ],
                  ] else ...[
                    if (groups.isEmpty) const _Empty('Nothing fixed here yet.'),
                    for (final MapEntry(key: place, value: items)
                        in groups.entries)
                      if (items.length == 1)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: _HealthCard(
                            key: ValueKey(items.first.id),
                            item: items.first,
                          ),
                        )
                      else
                        Card(
                          margin: const EdgeInsets.only(bottom: 10),
                          clipBehavior: Clip.antiAlias,
                          child: ExpansionTile(
                            shape: const Border(),
                            leading: CircleAvatar(
                              backgroundColor: const Color(0xFF1F9D55)
                                  .withValues(alpha: 0.12),
                              child: Text(
                                '${items.length}',
                                style: const TextStyle(
                                  color: Color(0xFF1F9D55),
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            title: Text(
                              place,
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            subtitle: Text(
                              '${items.length} times, last '
                              '${LabTime.stamp(items.first.createdAt, lab.now)}',
                            ),
                            childrenPadding: const EdgeInsets.fromLTRB(
                              8,
                              0,
                              8,
                              8,
                            ),
                            children: [
                              for (final item in items) ...[
                                _HealthCard(key: ValueKey(item.id), item: item),
                                const SizedBox(height: 8),
                              ],
                            ],
                          ),
                        ),
                    if (hidden > 0)
                      TextButton(
                        onPressed: () => setState(() => _older = true),
                        child: Text('Show $hidden older than 30 days'),
                      ),
                  ],
                ],
              ),
      ),
    );
  }
}

/// Open or Fixed, with how many: tap to show those.
class _CountTile extends StatelessWidget {
  const _CountTile({
    required this.label,
    required this.count,
    required this.color,
    required this.icon,
    required this.chosen,
    required this.onTap,
  });

  final String label;
  final int count;
  final Color color;
  final IconData icon;
  final bool chosen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: chosen
          ? color.withValues(alpha: 0.14)
          : Theme.of(context).cardColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: chosen ? color : AppTheme.line(context),
          width: chosen ? 2 : 1,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Icon(icon, color: color, size: 28),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$count',
                      style: TextStyle(
                        color: color,
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(label, style: AppTheme.label(context)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 28),
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: TextStyle(color: AppTheme.muted(context)),
    ),
  );
}

class _HealthCard extends StatelessWidget {
  const _HealthCard({super.key, required this.item});

  final HealthItem item;

  Future<void> _showPhoto(
    BuildContext context,
    LabState lab, {
    bool after = false,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    Uint8List? png;
    try {
      png = await lab.backend?.loadProblemPhoto(item.id, after: after);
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

  Future<void> _delete(BuildContext context, LabState lab) async {
    final yes = await confirmAction(
      context,
      title: 'Delete this record?',
      message:
          '${item.location}: ${item.note}\n\nIt is removed for everybody, '
          'with its photos, and cannot be brought back. Use this for wrong '
          'reports; a real problem that was repaired should be marked fixed.',
      action: 'Delete',
    );
    if (!yes || !context.mounted) return;
    await runAction(context, lab.deleteProblem(item), done: 'Record deleted.');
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
            if (item.fixNote case final note?) Hint('What was done: $note'),
            Wrap(
              children: [
                if (item.hasPhoto)
                  TextButton(
                    onPressed: () => _showPhoto(context, lab),
                    child: Text(
                      item.hasFixPhoto ? 'Photo before' : 'See photo',
                    ),
                  ),
                if (item.hasFixPhoto)
                  TextButton(
                    onPressed: () => _showPhoto(context, lab, after: true),
                    child: const Text('Photo after the fix'),
                  ),
                if (item.open && lab.canFixProblems)
                  TextButton(
                    onPressed: () => showModalBottomSheet<void>(
                      context: context,
                      isScrollControlled: true,
                      builder: (_) => _FixSheet(item: item),
                    ),
                    child: const Text('Mark fixed'),
                  ),
                if (lab.canDeleteProblems)
                  TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: AppTheme.dangerRed,
                    ),
                    onPressed: () => _delete(context, lab),
                    child: const Text('Delete'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Marks a problem fixed: what was done, and a photo of it fixed, both
/// optional.
class _FixSheet extends StatefulWidget {
  const _FixSheet({required this.item});

  final HealthItem item;

  @override
  State<_FixSheet> createState() => _FixSheetState();
}

class _FixSheetState extends State<_FixSheet> {
  final _note = TextEditingController();
  Uint8List? _photo;
  bool _busy = false;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final photo = await pickProblemPhoto(context);
    if (photo != null && mounted) setState(() => _photo = photo);
  }

  Future<void> _save() async {
    final lab = LabScope.of(context);
    final navigator = Navigator.of(context);
    setState(() => _busy = true);
    final ok = await runAction(
      context,
      lab.markFixed(widget.item, note: _note.text, photoPng: _photo),
      done: 'Marked as fixed.',
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final photo = _photo;
    return SheetBody(
      title: 'Mark fixed',
      children: [
        Hint('${widget.item.location}: ${widget.item.note}'),
        const SizedBox(height: 12),
        TextField(
          controller: _note,
          maxLength: 300,
          maxLines: 3,
          decoration: const InputDecoration(
            labelText: 'What was done (optional)',
            hintText: 'e.g. Replaced the bulb',
          ),
        ),
        if (photo != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.memory(photo, height: 160, fit: BoxFit.cover),
            ),
          ),
        OutlinedButton.icon(
          onPressed: _busy ? null : _pick,
          icon: const Icon(Icons.add_a_photo_outlined),
          label: Text(
            photo == null ? 'Add a photo of the fix' : 'Change photo',
          ),
        ),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: _busy ? null : _save,
          child: Text(_busy ? 'Saving' : 'Mark fixed'),
        ),
      ],
    );
  }
}
