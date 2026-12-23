import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../data/app_auth.dart';
import '../data/notify_store.dart';
import '../models/lab_models.dart';
import '../state/lab_state.dart';
import '../theme/app_theme.dart';
import '../widgets/action_feedback.dart';
import '../widgets/file_actions.dart';
import '../widgets/ui_kit.dart';

/// The signed-in person's own profile: their photo, phone number and
/// password. Name, email and role are set by an administrator.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  static Future<void> open(BuildContext context) =>
      Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => const ProfileScreen()));

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  late final _phone = TextEditingController(
    text: LabScope.of(context).me?.phone ?? '',
  );
  bool _busy = false;

  @override
  void dispose() {
    _phone.dispose();
    super.dispose();
  }

  Future<void> _changePhoto() async {
    final lab = LabScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final source = await choosePhotoSource(context);
    if (source == null || !mounted) return;
    try {
      // Small: everybody's phone loads everybody's picture.
      final file = await ImagePicker().pickImage(
        source: source,
        maxWidth: 256,
        maxHeight: 256,
        imageQuality: 80,
      );
      if (file == null || !mounted) return;
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      await runAction(context, lab.saveMyPhoto(bytes), done: 'Photo saved.');
    } catch (error) {
      debugPrint('Profile photo not picked: $error');
      showMessage(messenger, 'Could not open the photo.');
    }
  }

  Future<void> _editName(String current) async {
    final lab = LabScope.of(context);
    final controller = TextEditingController(text: current);
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Your name'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 60,
          textCapitalization: TextCapitalization.words,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(controller.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (name == null || !mounted) return;
    await runAction(context, lab.saveMyName(name), done: 'Name saved.');
  }

  Future<void> _savePhone() async {
    final lab = LabScope.of(context);
    setState(() => _busy = true);
    await runAction(context, lab.saveMyPhone(_phone.text), done: 'Saved.');
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final lab = LabScope.of(context);
    final me = lab.me;
    final theme = Theme.of(context);
    if (me == null) return const Scaffold(body: SizedBox.shrink());

    return Scaffold(
      appBar: AppBar(title: const Text('My profile')),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 32),
          children: [
            Center(
              child: Stack(
                children: [
                  UserAvatar(user: me, highlighted: true, radius: 48),
                  Positioned(
                    right: 0,
                    bottom: 0,
                    child: Material(
                      color: theme.colorScheme.primary,
                      shape: const CircleBorder(),
                      child: IconButton(
                        onPressed: _changePhoto,
                        tooltip: 'Change photo',
                        icon: Icon(
                          Icons.photo_camera,
                          color: theme.colorScheme.onPrimary,
                          size: 20,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Flexible(
                  child: Text(
                    me.name,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                if (lab.isAdmin)
                  IconButton(
                    onPressed: () => _editName(me.name),
                    tooltip: 'Change name',
                    icon: const Icon(Icons.edit_outlined, size: 20),
                  ),
              ],
            ),
            Text(
              me.role.label,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 24),
            SectionCard(
              title: 'Sign-in email',
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Row(
                    children: [
                      Icon(
                        lab.isAdmin ? Icons.mail_outline : Icons.lock_outline,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(me.email, style: theme.textTheme.bodyLarge),
                            if (!lab.isAdmin)
                              Text(
                                'Only an administrator can change it.',
                                style: AppTheme.label(context),
                              ),
                          ],
                        ),
                      ),
                      if (lab.isAdmin)
                        TextButton(
                          onPressed: () => showModalBottomSheet<void>(
                            context: context,
                            isScrollControlled: true,
                            builder: (_) => const _EmailSheet(),
                          ),
                          child: const Text('Change'),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            SectionCard(
              title: 'Phone (WhatsApp)',
              children: [
                const SizedBox(height: 8),
                TextFormField(
                  controller: _phone,
                  keyboardType: TextInputType.phone,
                  autovalidateMode: AutovalidateMode.onUserInteraction,
                  validator: (v) => NotifyList.phoneProblem(v ?? ''),
                  decoration: const InputDecoration(
                    labelText: 'Malaysian mobile',
                    hintText: '012-345 6789',
                    prefixIcon: Icon(Icons.phone_android),
                  ),
                ),
                const SizedBox(height: 10),
                FilledButton(
                  onPressed: _busy ? null : _savePhone,
                  child: Text(_busy ? 'Saving' : 'Save phone'),
                ),
                const SizedBox(height: 8),
              ],
            ),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                builder: (_) => const _PasswordSheet(),
              ),
              icon: const Icon(Icons.password),
              label: const Text('Change password'),
            ),
          ],
        ),
      ),
    );
  }
}

/// A new password, after the current one, twice.
class _PasswordSheet extends StatefulWidget {
  const _PasswordSheet();

  @override
  State<_PasswordSheet> createState() => _PasswordSheetState();
}

class _PasswordSheetState extends State<_PasswordSheet> {
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _again = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _again.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final auth = AuthScope.of(context);
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    String? error;
    if (_current.text.isEmpty) {
      error = 'Enter your current password.';
    } else if (_next.text.length < 6) {
      error = 'Use at least 6 characters.';
    } else if (_next.text != _again.text) {
      error = 'The two new passwords are not the same.';
    }
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await auth.changePassword(_current.text, _next.text);
    } on SignInFailure catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
        });
      }
      return;
    }
    navigator.pop();
    showMessage(messenger, 'Password changed.');
  }

  Widget _field(TextEditingController c, String label) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextField(
      controller: c,
      obscureText: true,
      decoration: InputDecoration(labelText: label),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return SheetBody(
      title: 'Change password',
      children: [
        _field(_current, 'Current password'),
        _field(_next, 'New password'),
        _field(_again, 'New password again'),
        if (_error case final error?)
          Hint(error, color: Theme.of(context).colorScheme.error),
        const SizedBox(height: 8),
        FilledButton(
          onPressed: _busy ? null : _save,
          child: Text(_busy ? 'Saving' : 'Change password'),
        ),
      ],
    );
  }
}

/// An administrator's new sign-in email: Firebase sends a link to it, and
/// it counts once the link is opened.
class _EmailSheet extends StatefulWidget {
  const _EmailSheet();

  @override
  State<_EmailSheet> createState() => _EmailSheetState();
}

class _EmailSheetState extends State<_EmailSheet> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final auth = AuthScope.of(context);
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final email = _email.text.trim();
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      setState(() => _error = 'Enter an email address.');
      return;
    }
    if (_password.text.isEmpty) {
      setState(() => _error = 'Enter your password.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await auth.changeEmail(_password.text, email);
    } on SignInFailure catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
        });
      }
      return;
    }
    navigator.pop();
    showMessage(
      messenger,
      'A link was sent to $email. Open it, then sign in again with the new '
      'email.',
    );
  }

  @override
  Widget build(BuildContext context) {
    return SheetBody(
      title: 'Change sign-in email',
      children: [
        const Hint(
          'We send a link to the new address. Your email changes only when '
          'you open it; until then, sign in as before.',
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _email,
          keyboardType: TextInputType.emailAddress,
          decoration: const InputDecoration(labelText: 'New email'),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _password,
          obscureText: true,
          decoration: const InputDecoration(
            labelText: 'Current password',
            helperText:
                'Only to check it is you. Your password stays the same.',
            helperMaxLines: 2,
          ),
        ),
        const SizedBox(height: 8),
        if (_error case final error?)
          Hint(error, color: Theme.of(context).colorScheme.error),
        const SizedBox(height: 8),
        FilledButton(
          onPressed: _busy ? null : _send,
          child: Text(_busy ? 'Sending' : 'Send link'),
        ),
      ],
    );
  }
}
