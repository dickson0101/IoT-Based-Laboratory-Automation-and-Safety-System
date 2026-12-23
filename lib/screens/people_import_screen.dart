import 'package:flutter/material.dart';

import '../data/app_auth.dart';
import '../logic/people_import.dart';
import '../models/lab_models.dart';
import '../state/lab_state.dart';
import '../theme/app_theme.dart';

/// People read from a file or a photo, to check before their accounts are
/// made: fix a role, remove a row, give one starting password, then add.
class PeopleImportScreen extends StatefulWidget {
  const PeopleImportScreen({super.key, required this.rows});

  final List<PersonRow> rows;

  @override
  State<PeopleImportScreen> createState() => _PeopleImportScreenState();
}

class _PeopleImportScreenState extends State<PeopleImportScreen> {
  late final List<PersonRow> _rows = [...widget.rows];
  final _password = TextEditingController();
  bool _hide = true;
  int? _adding; // how many are done while adding
  final List<String> _failed = [];

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  List<PersonRow> get _ready => [
    for (final r in _rows)
      if (r.problem == null) r,
  ];

  Future<void> _add() async {
    final lab = LabScope.of(context);
    final auth = AuthScope.of(context);
    final ready = _ready;
    final known = {for (final u in lab.users) u.email.toLowerCase()};
    setState(() {
      _adding = 0;
      _failed.clear();
    });
    for (final r in ready) {
      final email = r.email.trim();
      if (known.contains(email)) {
        _failed.add('${r.name}: already in the lab');
      } else {
        try {
          final id = await auth.createAccount(email, _password.text);
          final error = await lab.saveUser(
            LabUser(
              id: id,
              name: r.name.trim(),
              email: email,
              role: r.role,
              phone: r.phone.trim(),
            ),
          );
          if (error != null) _failed.add('${r.name}: $error');
        } on SignInFailure catch (e) {
          _failed.add('${r.name}: ${e.message}');
        }
      }
      if (!mounted) return;
      setState(() => _adding = (_adding ?? 0) + 1);
    }
    if (!mounted) return;
    final added = ready.length - _failed.length;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('$added added'),
        scrollable: true,
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_failed.isEmpty)
              const Text('Everyone can now sign in with the starting password.')
            else ...[
              Text('${_failed.length} not added:'),
              const SizedBox(height: 6),
              for (final f in _failed) Text(f),
            ],
          ],
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Done'),
          ),
        ],
      ),
    );
    if (mounted) Navigator.of(context).pop(added);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ready = _ready.length;
    final adding = _adding;
    final passwordOk = _password.text.length >= 6;

    return Scaffold(
      appBar: AppBar(title: Text('Check ${_rows.length} people')),
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: [
            TextField(
              controller: _password,
              obscureText: _hide,
              enabled: adding == null,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: 'Starting password for everyone',
                helperText: 'At least 6 characters',
                suffixIcon: IconButton(
                  tooltip: _hide ? 'Show' : 'Hide',
                  onPressed: () => setState(() => _hide = !_hide),
                  icon: Icon(_hide ? Icons.visibility : Icons.visibility_off),
                ),
              ),
            ),
            const SizedBox(height: 16),
            for (var i = 0; i < _rows.length; i++)
              _Row(
                row: _rows[i],
                enabled: adding == null,
                onRole: (role) =>
                    setState(() => _rows[i] = _rows[i].copyWith(role: role)),
                onRemove: () => setState(() => _rows.removeAt(i)),
              ),
            if (_rows.isEmpty)
              Text('Nobody left.', style: theme.textTheme.bodyLarge),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: adding != null
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    LinearProgressIndicator(
                      value: ready == 0 ? null : adding / ready,
                    ),
                    const SizedBox(height: 8),
                    Text('Adding $adding of $ready'),
                  ],
                )
              : FilledButton(
                  onPressed: ready > 0 && passwordOk ? _add : null,
                  child: Text(
                    ready == 0
                        ? 'Nobody ready'
                        : 'Add $ready ${ready == 1 ? 'person' : 'people'}',
                  ),
                ),
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    required this.row,
    required this.enabled,
    required this.onRole,
    required this.onRemove,
  });

  final PersonRow row;
  final bool enabled;
  final ValueChanged<UserRole> onRole;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final problem = row.problem;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      shape: problem == null
          ? null
          : RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppTheme.radius),
              side: BorderSide(color: theme.colorScheme.error, width: 1.5),
            ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 4, 10),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    row.name.isEmpty ? 'No name' : row.name,
                    style: theme.textTheme.titleSmall,
                  ),
                  Text(
                    [
                      if (row.email.isNotEmpty) row.email,
                      if (row.phone.isNotEmpty) row.phone,
                    ].join(' · '),
                    style: AppTheme.label(context),
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (problem != null)
                    Text(
                      '$problem It will be skipped.',
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                  DropdownButton<UserRole>(
                    value: row.role,
                    isDense: true,
                    onChanged: enabled
                        ? (r) => r == null ? null : onRole(r)
                        : null,
                    items: [
                      for (final r in UserRole.values)
                        DropdownMenuItem(value: r, child: Text(roleTab(r))),
                    ],
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Remove',
              onPressed: enabled ? onRemove : null,
              icon: const Icon(Icons.close),
            ),
          ],
        ),
      ),
    );
  }
}

/// The names the People tabs use.
String roleTab(UserRole role) => switch (role) {
  UserRole.administrator => 'Admin',
  UserRole.viewer => 'Lecturer',
  UserRole.technician => 'Technician',
  UserRole.student => 'Student',
};
