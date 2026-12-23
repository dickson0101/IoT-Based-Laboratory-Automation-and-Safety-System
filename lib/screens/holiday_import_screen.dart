import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/groq_client.dart';
import '../data/sheet_file.dart';
import '../data/timetable_photo_reader.dart';
import '../logic/history_export.dart';
import '../logic/holiday_import.dart';
import '../logic/lab_time.dart';
import '../models/lab_records.dart';
import '../state/lab_state.dart';
import '../theme/app_theme.dart';
import '../widgets/action_feedback.dart';
import '../widgets/file_actions.dart';
import '../widgets/ui_kit.dart';

/// The ways to add closed days, offered from the Closed days page.
Future<void> showAddClosedDays(
  BuildContext context, {
  required VoidCallback byHand,
}) async {
  final choice = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheetContext) {
      Widget item(IconData icon, String title, String sub, String value) =>
          ListTile(
            leading: Icon(icon),
            title: Text(title),
            subtitle: Text(sub),
            onTap: () => Navigator.of(sheetContext).pop(value),
          );
      return SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              item(
                Icons.public,
                'Malaysian public holidays',
                "From Google's holiday calendar; pick your state",
                'google',
              ),
              item(
                Icons.upload_file_outlined,
                'From a CSV or Excel file',
                'Columns: name, from, to',
                'file',
              ),
              item(
                Icons.photo_camera_outlined,
                'From a photo',
                'A printed holiday list or calendar',
                'photo',
              ),
              item(
                Icons.edit_calendar_outlined,
                'Add one by hand',
                'A name, the first and the last day',
                'hand',
              ),
              const Divider(),
              item(
                Icons.description_outlined,
                'Download a template',
                'Excel or CSV, to fill in',
                'template',
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      );
    },
  );
  if (choice == null || !context.mounted) return;
  switch (choice) {
    case 'hand':
      byHand();
    case 'google':
      await HolidayImportScreen.open(
        context,
        title: 'Malaysian public holidays',
        google: true,
        load: _googleLoader(),
      );
    case 'file':
      await _fromFile(context);
    case 'photo':
      await _fromPhoto(context);
    case 'template':
      await _saveTemplate(context);
  }
}

/// Fetches Google's calendar once, then reads it again for each state.
Future<List<HolidayDraft>> Function(String?) _googleLoader() {
  Future<String>? ics;
  return (state) async {
    ics ??= http
        .get(Uri.parse(HolidayImport.googleMalaysia))
        .timeout(const Duration(seconds: 20))
        .then((r) {
          if (r.statusCode != 200) {
            throw Exception('Google answered ${r.statusCode}');
          }
          return r.body;
        });
    return HolidayImport.fromIcs(await ics!, state: state);
  };
}

Future<void> _fromFile(BuildContext context) async {
  final messenger = ScaffoldMessenger.of(context);
  final List<HolidayDraft> drafts;
  final List<String> problems;
  try {
    final file = await pickSheetFile(
      'Choose a CSV (.csv) or Excel (.xlsx) file',
    );
    if (file == null) return;
    (drafts, problems) = HolidayImport.fromTable(
      readSheet(file.bytes, excel: file.excel),
    );
  } catch (error) {
    debugPrint('Holiday file not read: $error');
    showMessage(messenger, 'That file could not be read.');
    return;
  }
  if (!context.mounted) return;
  if (drafts.isEmpty) {
    showMessage(
      messenger,
      problems.isEmpty
          ? 'No days found. Start from the template.'
          : problems.first,
    );
    return;
  }
  await HolidayImportScreen.open(
    context,
    title: 'From the file',
    load: (_) async => drafts,
    problems: problems,
  );
}

Future<void> _fromPhoto(BuildContext context) async {
  final messenger = ScaffoldMessenger.of(context);
  if (!GroqClient.configured) {
    showMessage(messenger, 'Reading photos needs the AI key in this app.');
    return;
  }
  final source = await choosePhotoSource(context);
  if (source == null || !context.mounted) return;
  final XFile? picture;
  try {
    picture = await ImagePicker().pickImage(
      source: source,
      maxWidth: 2000,
      maxHeight: 2000,
      imageQuality: 90,
    );
  } catch (error) {
    debugPrint('Photo not picked: $error');
    showMessage(messenger, 'Could not open the photo.');
    return;
  }
  if (picture == null || !context.mounted) return;
  List<HolidayDraft>? drafts;
  String? failure;
  try {
    drafts = await showWaiting(context, 'Reading the holidays…', () async {
      final layout = await readPhotoLayout(picture!.path);
      return HolidayImport.parseAnswer(
        await GroqClient().askForJson(
          HolidayImport.prompt(layout, year: DateTime.now().year),
        ),
      );
    });
  } on GroqException catch (error) {
    failure = error.message;
  } catch (error) {
    debugPrint('Holiday photo not read: $error');
    failure = 'The photo could not be read. Try again.';
  }
  if (!context.mounted) return;
  if (drafts == null || drafts.isEmpty) {
    showMessage(messenger, failure ?? 'No holidays were found in the photo.');
    return;
  }
  final found = drafts;
  await HolidayImportScreen.open(
    context,
    title: 'From the photo',
    load: (_) async => found,
    problems: const ['Read by AI: check each date before adding.'],
  );
}

Future<void> _saveTemplate(BuildContext context) async {
  final messenger = ScaffoldMessenger.of(context);
  final excel = await chooseExcelOrCsv(
    context,
    excel: 'Excel template (.xlsx)',
    csv: 'CSV template (.csv)',
  );
  if (excel == null) return;
  final header = HolidayImport.header.split(',');
  final rows = HolidayImport.templateRows();
  await saveFileAs(
    messenger,
    title: 'Save template',
    name: 'closed-days-template.${excel ? 'xlsx' : 'csv'}',
    bytes: excel
        ? HistoryExport.excel('Closed days', header, rows)
        : HistoryExport.csv(header, rows),
    type: excel ? excelType : csvType,
  );
}

/// Days read from Google, a file or a photo: the administrator ticks which
/// to add. Only days still to come are shown.
class HolidayImportScreen extends StatefulWidget {
  const HolidayImportScreen({
    super.key,
    required this.title,
    required this.load,
    this.google = false,
    this.problems = const [],
  });

  final String title;
  final Future<List<HolidayDraft>> Function(String? state) load;

  /// Google's list: offers the state, for state holidays.
  final bool google;

  /// Rows that could not be read, or a warning.
  final List<String> problems;

  static Future<void> open(
    BuildContext context, {
    required String title,
    required Future<List<HolidayDraft>> Function(String? state) load,
    bool google = false,
    List<String> problems = const [],
  }) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => HolidayImportScreen(
        title: title,
        load: load,
        google: google,
        problems: problems,
      ),
    ),
  );

  @override
  State<HolidayImportScreen> createState() => _HolidayImportScreenState();
}

class _HolidayImportScreenState extends State<HolidayImportScreen> {
  static const _stateKey = 'holidayState';
  String? _state;
  Future<List<HolidayDraft>>? _drafts;
  int? _year;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    if (widget.google) {
      SharedPreferences.getInstance().then((prefs) {
        if (!mounted) return;
        setState(() {
          _state = prefs.getString(_stateKey);
          _drafts = widget.load(_state);
        });
      });
    } else {
      _drafts = widget.load(null);
    }
  }

  Future<void> _setState(String? state) async {
    setState(() {
      _state = state;
      _drafts = widget.load(state);
    });
    final prefs = await SharedPreferences.getInstance();
    if (state == null) {
      await prefs.remove(_stateKey);
    } else {
      await prefs.setString(_stateKey, state);
    }
  }

  bool _already(LabState lab, HolidayDraft d) =>
      lab.holidays.any((h) => h.from == d.from && h.to == d.to);

  Future<void> _add(LabState lab, List<HolidayDraft> picked) async {
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    setState(() => _busy = true);
    var added = 0;
    String? failure;
    final base = lab.newHolidayId();
    for (final (i, d) in picked.indexed) {
      final error = await lab.saveHoliday(
        Holiday(id: '$base-$i', name: d.name, from: d.from, to: d.to),
      );
      if (error == null) {
        added++;
      } else {
        failure ??= error;
      }
    }
    if (!mounted) return;
    setState(() => _busy = false);
    showMessage(
      messenger,
      failure == null
          ? 'Added $added closed ${added == 1 ? 'day' : 'days'}.'
          : 'Added $added. Not added: $failure',
    );
    if (failure == null) navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final lab = LabScope.of(context);
    final theme = Theme.of(context);
    final today = LabTime.key(LabTime.day(lab.labNow));
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: SafeArea(
        top: false,
        child: FutureBuilder<List<HolidayDraft>>(
          future: _drafts,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snap.hasError) {
              return const EmptyState(
                icon: Icons.cloud_off_outlined,
                title: 'Not loaded',
                message: 'Check the internet and try again.',
              );
            }
            final coming = [
              for (final d in snap.data ?? const <HolidayDraft>[])
                if (d.to.compareTo(today) >= 0) d,
            ];
            final years = {
              for (final d in coming) int.parse(d.from.substring(0, 4)),
            }.toList()..sort();
            final year = years.contains(_year) ? _year : years.firstOrNull;
            final shown = [
              for (final d in coming)
                if (year == null || d.from.startsWith('$year')) d,
            ];
            final picked = [
              for (final d in coming)
                if (d.picked && !_already(lab, d)) d,
            ];
            return Column(
              children: [
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                    children: [
                      if (widget.google) ...[
                        DropdownButtonFormField<String?>(
                          initialValue: _state,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Your state (for state holidays)',
                            prefixIcon: Icon(Icons.place_outlined),
                          ),
                          items: [
                            const DropdownMenuItem(
                              value: null,
                              child: Text('National holidays only'),
                            ),
                            for (final s in HolidayImport.states)
                              DropdownMenuItem(value: s, child: Text(s)),
                          ],
                          onChanged: _setState,
                        ),
                        const SizedBox(height: 12),
                      ],
                      for (final p in widget.problems)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Hint(p, color: const Color(0xFFB26A00)),
                        ),
                      if (years.length > 1)
                        Wrap(
                          spacing: 8,
                          children: [
                            for (final y in years)
                              ChoiceChip(
                                label: Text('$y'),
                                selected: y == year,
                                showCheckmark: false,
                                onSelected: (_) => setState(() => _year = y),
                              ),
                          ],
                        ),
                      const SizedBox(height: 8),
                      if (shown.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 24),
                          child: Text(
                            'No days still to come.',
                            textAlign: TextAlign.center,
                          ),
                        ),
                      for (final d in shown)
                        Builder(
                          builder: (context) {
                            final done = _already(lab, d);
                            return CheckboxListTile(
                              contentPadding: EdgeInsets.zero,
                              value: done || d.picked,
                              onChanged: done
                                  ? null
                                  : (on) =>
                                        setState(() => d.picked = on ?? false),
                              title: Text(
                                d.name,
                                style: theme.textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              subtitle: Text(
                                [
                                  _dates(d),
                                  if (done)
                                    'Already added'
                                  else if (d.note.isNotEmpty)
                                    d.note,
                                ].join('\n'),
                                style: AppTheme.label(context),
                              ),
                            );
                          },
                        ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: picked.isEmpty || _busy
                          ? null
                          : () => _add(lab, picked),
                      icon: const Icon(Icons.event_busy),
                      label: Text(
                        _busy
                            ? 'Adding'
                            : 'Add ${picked.length} closed ${picked.length == 1 ? 'day' : 'days'}',
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// "Fri 25 Dec 2026", or "Mon 18 Jan to Sun 24 Jan 2027".
String _dates(HolidayDraft d) {
  String show(String key, {bool year = true}) {
    final x = LabTime.dayOf(key);
    return '${LabTime.weekdayShort[x.weekday - 1]} ${x.day} '
        '${LabTime.months[x.month - 1]}${year ? ' ${x.year}' : ''}';
  }

  return d.from == d.to
      ? show(d.from)
      : '${show(d.from, year: false)} to ${show(d.to)}';
}
