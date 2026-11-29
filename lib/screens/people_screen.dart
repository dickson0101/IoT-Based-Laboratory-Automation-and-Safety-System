import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../data/app_auth.dart';
import '../data/groq_client.dart';
import '../data/sheet_file.dart';
import '../data/timetable_photo_reader.dart';
import '../logic/people_import.dart';
import '../models/lab_models.dart';
import '../state/lab_state.dart';
import '../theme/app_theme.dart';
import '../widgets/action_feedback.dart';
import '../widgets/ui_kit.dart';
import 'people_import_screen.dart';

/// Who has access to this laboratory, by role. Only administrators change
/// it; nobody can give themselves a profile. People can be added one by one,
/// or many at once from a CSV or Excel file or a photo of a printed list.
class PeopleScreen extends StatelessWidget {
  const PeopleScreen({super.key});

  static const _tabs = [
    UserRole.administrator,
    UserRole.viewer,
    UserRole.technician,
    UserRole.student,
  ];

  void _edit(BuildContext context, {LabUser? user, UserRole? role}) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _UserForm(user: user, initialRole: role),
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

  Future<void> _check(BuildContext context, List<PersonRow> rows) async {
    final messenger = ScaffoldMessenger.of(context);
    if (rows.isEmpty) {
      showMessage(messenger, 'Nobody was found.');
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute<int>(builder: (_) => PeopleImportScreen(rows: rows)),
    );
  }

  Future<void> _fromFile(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final List<PersonRow> rows;
    try {
      final file = await FilePicker.pickFile(
        dialogTitle: 'Choose a CSV or Excel file',
        type: FileType.custom,
        allowedExtensions: const ['csv', 'xlsx'],
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      rows = PeopleImport.fromTable(
        readSheet(bytes, excel: file.name.toLowerCase().endsWith('.xlsx')),
      );
    } catch (error) {
      debugPrint('People file not read: $error');
      showMessage(messenger, 'Could not read the file.');
      return;
    }
    if (context.mounted) await _check(context, rows);
  }

  Future<void> _fromPhoto(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    if (kIsWeb) {
      showMessage(messenger, 'Adding from a photo works in the phone app.');
      return;
    }
    if (!GroqClient.configured) {
      showMessage(messenger, 'AI is not set up in this app.');
      return;
    }
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Take a photo of the list'),
              onTap: () => Navigator.of(sheetContext).pop(ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Choose a picture or screenshot'),
              onTap: () => Navigator.of(sheetContext).pop(ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (source == null || !context.mounted) return;
    final picture = await ImagePicker().pickImage(
      source: source,
      maxWidth: 2400,
      imageQuality: 90,
    );
    if (picture == null || !context.mounted) return;
    final navigator = Navigator.of(context);
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const PopScope(
        canPop: false,
        child: AlertDialog(
          content: Row(
            children: [
              CircularProgressIndicator(),
              SizedBox(width: 20),
              Expanded(child: Text('Reading the list…')),
            ],
          ),
        ),
      ),
    );
    List<PersonRow>? rows;
    String? failure;
    try {
      final layout = await readPhotoLayout(picture.path);
      rows = PeopleImport.fromAnswer(
        await GroqClient().askForJson(PeopleImport.prompt(layout)),
      );
    } on GroqException catch (e) {
      failure = e.message;
    } on FormatException {
      failure = 'The AI answer could not be read. Try again.';
    }
    navigator.pop();
    if (!context.mounted) return;
    if (rows == null) {
      showMessage(messenger, failure ?? 'The photo could not be read.');
      return;
    }
    await _check(context, rows);
  }

  Future<void> _template(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await FilePicker.saveFile(
        dialogTitle: 'Save template',
        fileName: 'people-template.csv',
        bytes: utf8.encode(PeopleImport.template()),
        mimeType: 'text/csv',
      );
    } catch (error) {
      debugPrint('Template not saved: $error');
      showMessage(messenger, 'Could not save the file.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final lab = LabScope.of(context);

    return DefaultTabController(
      length: _tabs.length,
      child: Builder(
        builder: (context) => Scaffold(
          appBar: AppBar(
            title: const Text('People'),
            actions: [
              if (lab.isAdmin)
                IconButton(
                  onPressed: () => _edit(
                    context,
                    role: _tabs[DefaultTabController.of(context).index],
                  ),
                  icon: const Icon(Icons.person_add_alt),
                  tooltip: 'Add person',
                ),
            ],
            bottom: TabBar(
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              tabs: [
                for (final role in _tabs)
                  Tab(
                    text:
                        '${roleTab(role)} '
                        '${lab.users.where((u) => u.role == role).length}',
                  ),
              ],
            ),
          ),
          body: SafeArea(
            top: false,
            child: TabBarView(
              children: [
                for (final role in _tabs)
                  ListView(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                    children: [
                      if (lab.isAdmin) ...[
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            FilledButton.tonalIcon(
                              onPressed: () => _edit(context, role: role),
                              icon: const Icon(Icons.person_add_alt),
                              label: Text('Add ${roleTab(role).toLowerCase()}'),
                            ),
                            OutlinedButton.icon(
                              onPressed: () => _fromFile(context),
                              icon: const Icon(Icons.upload_file_outlined),
                              label: const Text('CSV / Excel'),
                            ),
                            OutlinedButton.icon(
                              onPressed: () => _fromPhoto(context),
                              icon: const Icon(Icons.document_scanner_outlined),
                              label: const Text('From a photo'),
                            ),
                            TextButton.icon(
                              onPressed: () => _template(context),
                              icon: const Icon(Icons.description_outlined),
                              label: const Text('Template'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                      ],
                      for (final user in lab.users)
                        if (user.role == role)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: _PersonCard(
                              user: user,
                              isMe: user.id == lab.me?.id,
                              onEdit: lab.isAdmin
                                  ? () => _edit(context, user: user)
                                  : null,
                              onRemove: lab.isAdmin && user.id != lab.me?.id
                                  ? () => _remove(context, user)
                                  : null,
                            ),
                          ),
                      if (lab.users.isEmpty)
                        const Text('Loading people.')
                      else if (!lab.users.any((u) => u.role == role))
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 24),
                          child: Text(
                            'No ${roleTab(role).toLowerCase()} yet.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: AppTheme.muted(context)),
                          ),
                        ),
                    ],
                  ),
              ],
            ),
          ),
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
  const _UserForm({this.user, this.initialRole});

  final LabUser? user;

  /// For someone new: the role of the tab it was opened from.
  final UserRole? initialRole;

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
  late UserRole _role =
      widget.user?.role ?? widget.initialRole ?? UserRole.student;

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
