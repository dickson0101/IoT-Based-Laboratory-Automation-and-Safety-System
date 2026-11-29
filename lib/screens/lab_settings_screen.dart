import 'package:flutter/material.dart';

import '../logic/lab_time.dart';
import '../state/lab_state.dart';
import '../theme/app_theme.dart';
import '../widgets/action_feedback.dart';
import '../widgets/ui_kit.dart';

/// The laboratory's own details and when it can be booked.
class LabSettingsScreen extends StatefulWidget {
  const LabSettingsScreen({super.key});

  @override
  State<LabSettingsScreen> createState() => _LabSettingsScreenState();
}

class _LabSettingsScreenState extends State<LabSettingsScreen> {
  final _formKey = GlobalKey<FormState>();
  late final LabState _lab = LabScope.of(context);
  late final _name = TextEditingController(text: _lab.settings.name);
  late final _building = TextEditingController(text: _lab.settings.building);
  late final _room = TextEditingController(text: _lab.settings.roomNumber);
  late int _from = _lab.settings.openFromMinute;
  late int _to = _lab.settings.openToMinute;
  late int _limit = _lab.settings.bookingLimitMinutes;
  late String? _semFrom = _lab.settings.semesterFrom;
  late String? _semTo = _lab.settings.semesterTo;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _building.dispose();
    _room.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    if (_semFrom != null &&
        _semTo != null &&
        _semTo!.compareTo(_semFrom!) < 0) {
      return;
    }
    setState(() => _busy = true);
    final saved = await runAction(
      context,
      _lab.saveSettings(
        _lab.settings.copyWith(
          name: _name.text.trim(),
          building: _building.text.trim(),
          roomNumber: _room.text.trim(),
          openFromMinute: _from,
          openToMinute: _to,
          bookingLimitMinutes: _limit,
          semesterFrom: _semFrom,
          semesterTo: _semTo,
          noSemester: _semFrom == null && _semTo == null,
        ),
      ),
      done: 'Laboratory details saved.',
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (saved) Navigator.of(context).maybePop();
  }

  Widget _field(String label, TextEditingController text, String hint) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: AppTheme.label(context)),
          const SizedBox(height: 6),
          TextFormField(
            controller: text,
            decoration: InputDecoration(hintText: hint),
            validator: text == _name
                ? (v) => (v ?? '').trim().isEmpty ? 'Enter the name.' : null
                : null,
          ),
        ],
      ),
    );
  }

  Widget _hour(String label, int value, ValueChanged<int> onChanged) {
    final times = {
      for (var m = 0; m <= 23 * 60 + 30; m += 30) m,
      value,
    }.toList()..sort();
    return DropdownButtonFormField<int>(
      initialValue: value,
      isExpanded: true,
      decoration: InputDecoration(labelText: label),
      items: [
        for (final m in times)
          DropdownMenuItem(value: m, child: Text(LabTime.clock(m))),
      ],
      onChanged: (picked) {
        if (picked != null) setState(() => onChanged(picked));
      },
    );
  }

  Future<void> _pickDate({required bool start}) async {
    final now = DateTime.now();
    final current = start ? _semFrom : _semTo;
    final picked = await showDatePicker(
      context: context,
      initialDate: current == null ? now : DateTime.parse(current),
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 3),
      helpText: start ? 'Semester starts' : 'Semester ends',
    );
    if (picked == null) return;
    final key = LabTime.key(
      DateTime.utc(picked.year, picked.month, picked.day),
    );
    setState(() => start ? _semFrom = key : _semTo = key);
  }

  Widget _dateButton(String label, String? key, {required bool start}) {
    return OutlinedButton.icon(
      onPressed: () => _pickDate(start: start),
      icon: const Icon(Icons.event_outlined),
      label: Text(
        key == null
            ? label
            : '$label: ${LabTime.date(DateTime.parse('${key}T00:00:00Z'))}',
      ),
    );
  }

  List<int> _limits() {
    final hours = {60, 120, 180, 240, 360, 480, _limit}..remove(0);
    return [...hours.toList()..sort(), 0];
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Laboratory')),
      body: SafeArea(
        top: false,
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
            children: [
              _field('Laboratory name', _name, 'e.g. Engineering Lab B-03'),
              _field('Building and level', _building, 'e.g. Block B, Level 3'),
              _field('Room number', _room, 'e.g. B-03'),
              const SizedBox(height: 8),
              const SectionHeader(title: 'Can be booked'),
              _hour('From', _from, (m) => _from = m),
              const SizedBox(height: 14),
              _hour('Until', _to, (m) => _to = m),
              const SizedBox(height: 24),
              const SectionHeader(title: 'Semester'),
              _dateButton('Starts', _semFrom, start: true),
              const SizedBox(height: 10),
              _dateButton('Ends', _semTo, start: false),
              if (_semFrom != null || _semTo != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: () => setState(() => _semFrom = _semTo = null),
                    child: const Text('No semester dates'),
                  ),
                ),
              if (_semFrom != null &&
                  _semTo != null &&
                  _semTo!.compareTo(_semFrom!) < 0)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    'The end is before the start.',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              const SizedBox(height: 24),
              const SectionHeader(title: 'Without approval'),
              DropdownButtonFormField<int>(
                initialValue: _limit,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'One person, one day',
                ),
                items: [
                  for (final minutes in _limits())
                    DropdownMenuItem(
                      value: minutes,
                      child: Text(
                        minutes == 0 ? 'No limit' : LabTime.hours(minutes),
                      ),
                    ),
                ],
                onChanged: (minutes) =>
                    setState(() => _limit = minutes ?? _limit),
              ),
              const SizedBox(height: 8),
              const Hint(
                'Longer bookings wait for an administrator. Administrators '
                'have no limit.',
              ),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: _busy ? null : _save,
                child: Text(_busy ? 'Saving' : 'Save changes'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
