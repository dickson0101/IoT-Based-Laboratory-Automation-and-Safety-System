import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../state/lab_state.dart';
import '../theme/app_theme.dart';
import '../widgets/action_feedback.dart';
import '../widgets/file_actions.dart';
import '../widgets/ui_kit.dart';

/// The database takes at most 1 MB a document; the rules allow 700 KB.
const _photoLimit = 700000;

/// Shrinks a picked photo to a PNG small enough to store. Null when it is
/// not a picture, or cannot be made small enough.
Future<Uint8List?> shrinkPhoto(Uint8List original) async {
  try {
    for (final width in [640, 480, 360, 240]) {
      final codec = await ui.instantiateImageCodec(
        original,
        targetWidth: width,
      );
      final frame = await codec.getNextFrame();
      final data = await frame.image.toByteData(format: ui.ImageByteFormat.png);
      frame.image.dispose();
      codec.dispose();
      final png = data?.buffer.asUint8List();
      if (png != null && png.length <= _photoLimit) return png;
    }
  } catch (error) {
    debugPrint('Could not read that picture: $error');
  }
  return null;
}

/// The camera, or a picture already on the phone, through the phone's own
/// picker, sized down and saved as JPEG (so a camera photo in the phone's own
/// format, HEIF on many phones, can be read too), then made small enough to
/// store. Null when nothing was picked or it could not be used (the person
/// is told).
Future<Uint8List?> pickProblemPhoto(BuildContext context) async {
  final messenger = ScaffoldMessenger.of(context);
  final source = await choosePhotoSource(context);
  if (source == null) return null;
  try {
    final file = await ImagePicker().pickImage(
      source: source,
      maxWidth: 1280,
      maxHeight: 1280,
      imageQuality: 85,
    );
    if (file == null) return null;
    final small = await shrinkPhoto(await file.readAsBytes());
    if (small == null) {
      showMessage(messenger, 'That picture could not be used.');
    }
    return small;
  } catch (error) {
    debugPrint('Photo not picked: $error');
    showMessage(messenger, 'Could not open the photo.');
    return null;
  }
}

/// Anyone signed in can say what is wrong: where, a sentence, and a photo
/// if they have one.
class ReportProblemScreen extends StatefulWidget {
  const ReportProblemScreen({super.key});

  @override
  State<ReportProblemScreen> createState() => _ReportProblemScreenState();
}

class _ReportProblemScreenState extends State<ReportProblemScreen> {
  final _formKey = GlobalKey<FormState>();
  final _location = TextEditingController();
  final _note = TextEditingController();
  Uint8List? _photo;
  bool _busy = false;

  @override
  void dispose() {
    _location.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _pickPhoto() async {
    final photo = await pickProblemPhoto(context);
    if (photo != null && mounted) setState(() => _photo = photo);
  }

  Future<void> _send() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final lab = LabScope.of(context);
    setState(() => _busy = true);
    final sent = await runAction(
      context,
      lab.reportProblem(
        location: _location.text,
        note: _note.text,
        photoPng: _photo,
      ),
      done: 'Reported. A technician will see it.',
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (sent) Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final photo = _photo;

    return Scaffold(
      appBar: AppBar(title: const Text('Report a problem')),
      body: SafeArea(
        top: false,
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            children: [
              Text('Where is it?', style: AppTheme.label(context)),
              const SizedBox(height: 6),
              TextFormField(
                controller: _location,
                maxLength: 60,
                decoration: const InputDecoration(
                  hintText: 'e.g. Rear bench, left socket',
                ),
                validator: (v) =>
                    (v ?? '').trim().isEmpty ? 'Say where it is.' : null,
              ),
              const SizedBox(height: 8),
              Text('What is wrong?', style: AppTheme.label(context)),
              const SizedBox(height: 6),
              TextFormField(
                controller: _note,
                maxLength: 300,
                minLines: 2,
                maxLines: 5,
                decoration: const InputDecoration(
                  hintText: 'e.g. The light keeps flickering',
                ),
                validator: (v) =>
                    (v ?? '').trim().isEmpty ? 'Say what is wrong.' : null,
              ),
              const SizedBox(height: 8),
              if (photo != null) ...[
                Image.memory(photo, height: 180, semanticLabel: 'Your photo'),
                TextButton(
                  onPressed: () => setState(() => _photo = null),
                  child: const Text('Remove photo'),
                ),
              ] else
                OutlinedButton.icon(
                  onPressed: _busy ? null : _pickPhoto,
                  icon: const Icon(Icons.add_photo_alternate_outlined),
                  label: const Text('Add a photo (optional)'),
                ),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: _busy ? null : _send,
                child: Text(_busy ? 'Sending' : 'Send report'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
