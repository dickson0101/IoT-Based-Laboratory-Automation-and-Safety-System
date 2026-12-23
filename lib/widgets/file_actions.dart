import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:image_picker/image_picker.dart';

import 'ui_kit.dart';

/// Choosing and saving files and pictures: the steps every page shares.

const csvType = 'text/csv';
const excelType =
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';

/// Asks where a photo comes from. Null when the person closes the sheet.
Future<ImageSource?> choosePhotoSource(
  BuildContext context, {
  String camera = 'Take a photo',
  String? cameraHint,
  String gallery = 'Choose a picture',
}) => showModalBottomSheet<ImageSource>(
  context: context,
  showDragHandle: true,
  builder: (sheetContext) => SafeArea(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ListTile(
          leading: const Icon(Icons.photo_camera_outlined),
          title: Text(camera),
          subtitle: cameraHint == null ? null : Text(cameraHint),
          onTap: () => Navigator.of(sheetContext).pop(ImageSource.camera),
        ),
        ListTile(
          leading: const Icon(Icons.photo_library_outlined),
          title: Text(gallery),
          onTap: () => Navigator.of(sheetContext).pop(ImageSource.gallery),
        ),
        const SizedBox(height: 8),
      ],
    ),
  ),
);

/// Asks for Excel (true) or CSV (false). Null when the person closes it.
Future<bool?> chooseExcelOrCsv(
  BuildContext context, {
  String excel = 'Excel (.xlsx)',
  String csv = 'CSV (.csv)',
}) => showModalBottomSheet<bool>(
  context: context,
  showDragHandle: true,
  builder: (sheetContext) => SafeArea(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ListTile(
          leading: const Icon(Icons.grid_on_outlined),
          title: Text(excel),
          onTap: () => Navigator.of(sheetContext).pop(true),
        ),
        ListTile(
          leading: const Icon(Icons.description_outlined),
          title: Text(csv),
          onTap: () => Navigator.of(sheetContext).pop(false),
        ),
        const SizedBox(height: 8),
      ],
    ),
  ),
);

/// Lets the person pick a CSV or Excel file. Null when nothing was picked.
Future<({Uint8List bytes, bool excel})?> pickSheetFile(String title) async {
  final file = await FilePicker.pickFile(
    dialogTitle: title,
    type: FileType.custom,
    allowedExtensions: const ['csv', 'xlsx'],
  );
  if (file == null) return null;
  return (
    bytes: await file.readAsBytes(),
    excel: file.name.toLowerCase().endsWith('.xlsx'),
  );
}

/// Opens the phone's "save as" window; says [failed] when it did not work.
Future<void> saveFileAs(
  ScaffoldMessengerState messenger, {
  required String title,
  required String name,
  required Uint8List bytes,
  required String type,
  String failed = 'Could not save the file.',
}) async {
  try {
    await FilePicker.saveFile(
      dialogTitle: title,
      fileName: name,
      bytes: bytes,
      mimeType: type,
    );
  } catch (error) {
    debugPrint('$name not saved: $error');
    showMessage(messenger, failed);
  }
}

/// The widget under [key] (a [RepaintBoundary]) as a PNG picture.
Future<Uint8List?> pictureOf(GlobalKey key, {required double sharpness}) async {
  final boundary =
      key.currentContext?.findRenderObject() as RenderRepaintBoundary?;
  if (boundary == null) return null;
  final image = await boundary.toImage(pixelRatio: sharpness);
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  return png?.buffer.asUint8List();
}

/// Shows [message] with a spinner that cannot be tapped away, until [work]
/// is done.
Future<T> showWaiting<T>(
  BuildContext context,
  String message,
  Future<T> Function() work,
) async {
  final navigator = Navigator.of(context);
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => PopScope(
      canPop: false,
      child: AlertDialog(
        content: Row(
          children: [
            const CircularProgressIndicator(),
            const SizedBox(width: 20),
            Expanded(child: Text(message)),
          ],
        ),
      ),
    ),
  );
  try {
    return await work();
  } finally {
    navigator.pop();
  }
}
