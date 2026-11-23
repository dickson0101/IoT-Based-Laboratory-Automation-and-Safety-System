import 'package:flutter/material.dart';

import '../data/app_auth.dart';
import '../models/lab_models.dart';
import '../state/lab_state.dart';
import '../theme/app_theme.dart';
import '../widgets/action_feedback.dart';
import '../widgets/ui_kit.dart';

/// Who has access to this laboratory. Only administrators change it; nobody
/// can give themselves a profile.
class PeopleScreen extends StatelessWidget {
  const PeopleScreen({super.key});

  void _edit(BuildContext context, {LabUser? user}) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _UserForm(user: user),
    );
  }

  Future<void> _remove(BuildContext context, LabUser user) async {
    final lab = LabScope.of(context);
    final yes = await confirmAction(
      context,
      title: 'Remove ${user.name}?',
      message:
          'They lose all access to this laboratory. Their name stays on what '
          'they already handled.',
      action: 'Remove',
    );
    if (!yes || !context.mounted) return;
    await runAction(
      context,
      lab.removeUser(user),
      done: '${user.name} removed.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final lab = LabScope.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('People'),
        actions: [
          if (lab.isAdmin)
            IconButton(
              onPressed: () => _edit(context),
              icon: const Icon(Icons.person_add_alt),
              tooltip: 'Add person',
            ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: [
            for (final user in lab.users)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _PersonCard(
                  user: user,
                  isMe: user.id == lab.me?.id,
                  onEdit: lab.isAdmin ? () => _edit(context, user: user) : null,
                  onRemove: lab.isAdmin && user.id != lab.me?.id
                      ? () => _remove(context, user)
                      : null,
                ),
              ),
            if (lab.users.isEmpty) const Text('Loading people.'),
          ],
        ),
      ),
    );
  }
}

class _PersonCard extends StatelessWidget {
  const _PersonCard({
    required this.user,
    required this.isMe,
    required this.onEdit,
    required this.onRemove,
  });

  final LabUser user;
  final bool isMe;
  final VoidCallback? onEdit;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 13, 10, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                UserAvatar(user: user, highlighted: isMe, radius: 21),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isMe ? '${user.name} (you)' : user.name,
                        style: theme.textTheme.titleSmall,
                      ),
                      Text(
                        user.email,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: AppTheme.muted(context),
                        ),
                      ),
                      Text(
                        user.role.label,
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (user.phone.trim().isNotEmpty) Hint(user.phone),
                    ],
                  ),
                ),
              ],
            ),
            if (onEdit != null || onRemove != null)
              Wrap(
                children: [
                  if (onEdit != null)
                    TextButton(onPressed: onEdit, child: const Text('Edit')),
                  if (onRemove != null)
                    TextButton(
                      onPressed: onRemove,
                      style: TextButton.styleFrom(
                        foregroundColor: theme.colorScheme.error,
                      ),
                      child: const Text('Remove'),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

/// Add or edit one person.
class _UserForm extends StatefulWidget {
  const _UserForm({this.user});

  final LabUser? user;

  @override
  State<_UserForm> createState() => _UserFormState();
}

class _UserFormState extends State<_UserForm> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.user?.name);
  late final _email = TextEditingController(text: widget.user?.email);
  late final _phone = TextEditingController(text: widget.user?.phone);
  final _password = TextEditingController();

  // The least access, unless someone chooses more.
  late UserRole _role = widget.user?.role ?? UserRole.student;

  /// The sign-in made on an earlier try, so a retry does not make it again.
  ({String id, String email})? _created;
  bool _saving = false;
  String? _error;

  bool get _isNew => widget.user == null;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _phone.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final lab = LabScope.of(context);
    final auth = AuthScope.of(context);
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final name = _name.text.trim();
    setState(() {
      _saving = true;
      _error = null;
    });

    String? error;
    LabUser? person = widget.user?.copyWith(
      name: name,
      role: _role,
      phone: _phone.text.trim(),
    );
    if (person == null) {
      final email = _email.text.trim();
      try {
        var created = _created;
        if (created == null || created.email != email) {
          created = (
            id: await auth.createAccount(email, _password.text),
            email: email,
          );
          _created = created;
        }
        person = LabUser(
          id: created.id,
          name: name,
          email: email,
          role: _role,
          phone: _phone.text.trim(),
        );
      } on SignInFailure catch (e) {
        error = e.message;
      }
    }
    if (person != null) error = await lab.saveUser(person);

    if (!mounted) return;
    if (error != null) {
      setState(() {
        _saving = false;
        _error = error;
      });
      return;
    }
    navigator.pop();
    showMessage(messenger, _isNew ? '$name added.' : '$name updated.');
  }

  @override
  Widget build(BuildContext context) {
    final isMe =
        widget.user != null && widget.user!.id == LabScope.of(context).me?.id;

    return Form(
      key: _formKey,
      child: SheetBody(
        title: _isNew ? 'Add person' : 'Edit person',
        children: [
          TextFormField(
            controller: _name,
            decoration: const InputDecoration(labelText: 'Full name'),
            validator: (v) =>
                (v ?? '').trim().isEmpty ? 'Enter the name.' : null,
          ),
          const SizedBox(height: 14),
          if (_isNew) ...[
            TextFormField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(labelText: 'Work email'),
              validator: (value) {
                final text = (value ?? '').trim();
                if (text.isEmpty) return 'Enter a work email address.';
                if (!text.contains('@') || !text.contains('.')) {
                  return 'That does not look like an email address.';
                }
                return null;
              },
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _password,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Password',
                helperText:
                    'At least 6 characters. They sign in with this email '
                    'and password.',
                helperMaxLines: 3,
              ),
              validator: (v) =>
                  (v ?? '').length < 6 ? 'Use at least 6 characters.' : null,
            ),
            const SizedBox(height: 14),
          ],
          TextFormField(
            controller: _phone,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(labelText: 'Phone (optional)'),
          ),
          const SizedBox(height: 14),
          if (isMe)
            Hint(
              'Your role is ${_role.label}. Another administrator changes it.',
            )
          else
            DropdownButtonFormField<UserRole>(
              initialValue: _role,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: 'Role',
                helperText: _role.description,
                helperMaxLines: 3,
              ),
              items: [
                for (final role in UserRole.values)
                  DropdownMenuItem(value: role, child: Text(role.label)),
              ],
              onChanged: (role) => setState(() => _role = role ?? _role),
            ),
          if (_error case final error?) ...[
            const SizedBox(height: 12),
            Hint(error, color: Theme.of(context).colorScheme.error),
          ],
          const SizedBox(height: 18),
          FilledButton(
            onPressed: _saving ? null : _save,
            child: Text(_saving ? 'Saving' : (_isNew ? 'Add' : 'Save')),
          ),
        ],
      ),
    );
  }
}
