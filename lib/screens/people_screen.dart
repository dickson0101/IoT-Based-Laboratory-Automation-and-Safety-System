import 'package:flutter/material.dart';

import '../data/app_auth.dart';
import '../models/lab_models.dart';
import '../state/lab_state.dart';
import '../theme/app_theme.dart';
import '../widgets/ui_kit.dart';

/// Who has access to this laboratory.
///
/// Acknowledging an alert is only worth anything if it can name which colleague
/// took it, so the app needs more than one account. Roles decide who may
/// operate the room, who may only watch, and who may manage this list.
class PeopleScreen extends StatelessWidget {
  const PeopleScreen({super.key});

  Future<void> _edit(BuildContext context, {LabUser? user}) async {
    final state = LabScope.of(context);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(sheetContext).viewInsets.bottom,
        ),
        child: _UserForm(user: user, state: state),
      ),
    );
  }

  /// Switching account asks for that person's password.
  ///
  /// Anybody being able to become a colleague would make an acknowledgement
  /// meaningless, since it records a name. The field is interface only in this
  /// build; a shipped one would verify it.
  Future<void> _signIn(BuildContext context, LabUser user) async {
    final state = LabScope.of(context);

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Sign in as ${user.name}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Alerts you acknowledge will be recorded against this account.',
              style: Theme.of(dialogContext).textTheme.bodySmall
                  ?.copyWith(color: AppTheme.muted(dialogContext), height: 1.5),
            ),
            const SizedBox(height: 16),
            TextField(
              obscureText: true,
              autofocus: true,
              decoration: InputDecoration(
                labelText: '${user.name.split(' ').first}’s password',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Sign in'),
          ),
        ],
      ),
    );

    if (confirmed != true || !context.mounted) return;

    if (state.signInAs(user)) {
      showAppSnackBar(context, 'Signed in as ${user.name}.');
    } else {
      showAppSnackBar(
        context,
        'Only an administrator can switch account here.',
      );
    }
  }

  Future<void> _confirmRemove(BuildContext context, LabUser user) async {
    final state = LabScope.of(context);

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Remove person'),
        content: Text(
          '${user.name} will lose access to this laboratory. Alerts they '
          'already acknowledged keep their name.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );

    if (confirmed != true || !context.mounted) return;

    if (state.removeUser(user)) {
      showAppSnackBar(context, '${user.name} removed.');
    } else {
      showAppSnackBar(
        context,
        'You cannot remove the account you are signed in as.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = LabScope.of(context);
    final theme = Theme.of(context);
    final muted = AppTheme.muted(context);
    final canManage = state.canManagePeople;

    return Scaffold(
      appBar: AppBar(title: const Text('People')),
      floatingActionButton: canManage
          ? FloatingActionButton.extended(
              onPressed: () => _edit(context),
              elevation: 0,
              icon: const Icon(Icons.person_add_alt, size: 20),
              label: const Text('Add person'),
            )
          : null,
      body: SafeArea(
        top: false,
        child: ListView(
          padding: EdgeInsets.fromLTRB(16, 16, 16, canManage ? 90 : 24),
          children: [
            for (final user in state.users) ...[
              _PersonCard(
                user: user,
                canManage: canManage,
                onEdit: () => _edit(context, user: user),
                onRemove: () => _confirmRemove(context, user),
                // Real accounts change hands by signing out and in with
                // the person's own password, never from here.
                onSignIn: state.liveAccounts
                    ? null
                    : () => _signIn(context, user),
              ),
              const SizedBox(height: 10),
            ],
            if (!canManage) ...[
              const SizedBox(height: 8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.lock_outline, size: 15, color: muted),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      'Only an administrator can change access.',
                      style: theme.textTheme.bodySmall?.copyWith(color: muted),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _PersonCard extends StatelessWidget {
  const _PersonCard({
    required this.user,
    required this.canManage,
    required this.onEdit,
    required this.onRemove,
    required this.onSignIn,
  });

  final LabUser user;
  final bool canManage;
  final VoidCallback onEdit;
  final VoidCallback onRemove;
  final VoidCallback? onSignIn;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = AppTheme.muted(context);

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 13, 10, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                UserAvatar(user: user, radius: 21),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              user.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleSmall,
                            ),
                          ),
                          if (user.isSignedIn) ...[
                            const SizedBox(width: 8),
                            const _YouTag(),
                          ],
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        user.email,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: muted,
                        ),
                      ),
                      if (user.canReceiveWhatsApp) ...[
                        const SizedBox(height: 1),
                        Text(
                          user.phone,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: muted,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 11),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
              decoration: BoxDecoration(
                color: AppTheme.raised(context),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  Icon(user.role.icon, size: 15, color: muted),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          user.role.label,
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          user.role.description,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: muted,
                            fontSize: 14,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (user.notifyByEmail || user.notifyByWhatsApp) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Icon(
                    Icons.notifications_active_outlined,
                    size: 14,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Notified by '
                    '${[if (user.notifyByEmail) 'email', if (user.notifyByWhatsApp) 'WhatsApp'].join(' and ')}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 4),
            Row(
              children: [
                if (!user.isSignedIn && canManage && onSignIn != null)
                  TextButton(
                    onPressed: onSignIn,
                    child: const Text('Sign in as'),
                  ),
                const Spacer(),
                if (canManage)
                  TextButton(onPressed: onEdit, child: const Text('Edit')),
                if (canManage && !user.isSignedIn)
                  TextButton(
                    onPressed: onRemove,
                    style: TextButton.styleFrom(
                      foregroundColor: Theme.of(context).colorScheme.error,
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

class _YouTag extends StatelessWidget {
  const _YouTag();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: scheme.primary.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        'You',
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.4,
          color: scheme.primary,
        ),
      ),
    );
  }
}

/// Add or edit one person.
class _UserForm extends StatefulWidget {
  const _UserForm({required this.user, required this.state});

  final LabUser? user;
  final LabState state;

  @override
  State<_UserForm> createState() => _UserFormState();
}

class _UserFormState extends State<_UserForm> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name = TextEditingController(
    text: widget.user?.name ?? '',
  );
  late final TextEditingController _email = TextEditingController(
    text: widget.user?.email ?? '',
  );
  late final TextEditingController _phone = TextEditingController(
    text: widget.user?.phone ?? '',
  );
  final _password = TextEditingController();
  late UserRole _role = widget.user?.role ?? UserRole.technician;
  bool _saving = false;
  String? _error;

  bool get _isNew => widget.user == null;

  /// With real accounts, a new person gets a sign-in account of their own;
  /// otherwise the password field is only part of the demo.
  bool get _createsAccount => _isNew && widget.state.liveAccounts;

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

    final name = _name.text.trim();
    if (_isNew) {
      String? accountId;
      if (_createsAccount) {
        setState(() {
          _saving = true;
          _error = null;
        });
        try {
          accountId = await AuthScope.of(context)
              .createAccount(_email.text.trim(), _password.text);
        } on SignInFailure catch (e) {
          if (!mounted) return;
          setState(() {
            _saving = false;
            _error = e.message;
          });
          return;
        }
        if (!mounted) return;
      }
      widget.state.addUser(
        id: accountId,
        name: name,
        email: _email.text.trim(),
        role: _role,
        phone: _phone.text.trim(),
      );
    } else {
      widget.state.updateUser(
        widget.user!,
        name: name,
        email: _email.text.trim(),
        role: _role,
        phone: _phone.text.trim(),
      );
    }

    Navigator.of(context).pop();
    showAppSnackBar(context, _isNew ? '$name added.' : '$name updated.');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = AppTheme.muted(context);

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _isNew ? 'Add person' : 'Edit person',
                style: theme.textTheme.titleLarge,
              ),
              const SizedBox(height: 18),

              // --- profile photo ---
              Center(
                child: Column(
                  children: [
                    Stack(
                      clipBehavior: Clip.none,
                      children: [
                        CircleAvatar(
                          radius: 34,
                          backgroundColor: AppTheme.raised(context),
                          child: Icon(
                            Icons.person_outline,
                            size: 32,
                            color: muted,
                          ),
                        ),
                        Positioned(
                          right: -2,
                          bottom: -2,
                          child: Material(
                            color: theme.colorScheme.primary,
                            shape: const CircleBorder(),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              onTap: () => showAppSnackBar(
                                context,
                                'Photo upload is not connected in this build.',
                              ),
                              child: const Padding(
                                padding: EdgeInsets.all(7),
                                child: Icon(
                                  Icons.photo_camera_outlined,
                                  size: 15,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'Profile photo',
                      style: theme.textTheme.bodySmall?.copyWith(color: muted),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 22),

              const _Label('Full name'),
              TextFormField(
                controller: _name,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(hintText: 'e.g. Nurul Aina'),
                validator: (value) =>
                    (value?.trim().isEmpty ?? true) ? 'Enter the name.' : null,
              ),
              const SizedBox(height: 16),

              const _Label('Work email'),
              TextFormField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(
                  hintText: 'name@university.edu',
                ),
                validator: (value) {
                  final text = value?.trim() ?? '';
                  if (text.isEmpty) return 'Enter a work email address.';
                  if (!text.contains('@') || !text.contains('.')) {
                    return 'That does not look like an email address.';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 16),

              const _Label('WhatsApp number'),
              TextFormField(
                controller: _phone,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  hintText: 'e.g. +60 12-345 6789',
                  helperText: 'Optional. Needed for WhatsApp alerts.',
                ),
              ),
              const SizedBox(height: 20),

              _Label(_isNew ? 'Password' : 'New password'),
              TextFormField(
                controller: _password,
                obscureText: true,
                decoration: InputDecoration(
                  hintText: _isNew
                      ? 'Set a sign-in password'
                      : 'Leave blank to keep the current one',
                  helperText: _createsAccount
                      ? 'At least 6 characters. Give it to the person; they '
                            'sign in with this email and password.'
                      : null,
                  helperMaxLines: 3,
                ),
                validator: (value) =>
                    _createsAccount && (value ?? '').length < 6
                    ? 'Use at least 6 characters.'
                    : null,
              ),
              const SizedBox(height: 20),

              const _Label('Role'),
              RadioGroup<UserRole>(
                groupValue: _role,
                onChanged: (value) => setState(() => _role = value ?? _role),
                child: Column(
                  children: [
                    for (final role in UserRole.values)
                      RadioListTile<UserRole>(
                        value: role,
                        contentPadding: EdgeInsets.zero,
                        visualDensity: VisualDensity.compact,
                        title: Text(
                          role.label,
                          style: theme.textTheme.bodyMedium,
                        ),
                        subtitle: Text(
                          role.description,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: muted,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      onPressed: _saving ? null : _save,
                      child: Text(
                        _saving
                            ? 'Creating…'
                            : _isNew
                            ? 'Add'
                            : 'Save',
                      ),
                    ),
                  ),
                ],
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(text, style: AppTheme.label(context)),
    );
  }
}
