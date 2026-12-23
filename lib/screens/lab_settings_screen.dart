import 'package:flutter/material.dart';

import '../logic/lab_time.dart';
import '../state/lab_state.dart';
import '../theme/app_theme.dart';
import '../widgets/action_feedback.dart';
import '../widgets/ui_kit.dart';
import 'holidays_screen.dart';
import 'semesters_screen.dart';

/// The laboratory's own details and when it can be booked.
class LabSettingsScreen extends StatefulWidget {
  const LabSettingsScreen({super.key});

  @override
  State<LabSettingsScreen> createState() => _LabSettingsScreenState();
}

class _LabSettingsScreenState extends State<LabSettingsScreen> {
  final _formKey = GlobalKey<FormState>();
  late final LabState _lab = LabScope.of(context);

  /// One line for the name and where it is. Older setups kept the
  /// building and room apart; they join the name here and are cleared on
  /// save.
  late final _name = TextEditingController(text: _joined());

  String _joined() {
    final s = _lab.settings;
    var line = s.name.trim();
    for (final part in [s.building.trim(), s.roomNumber.trim()]) {
      if (part.isEmpty) continue;
      if (line.toLowerCase().contains(part.toLowerCase())) continue;
      line = line.isEmpty ? part : '$line, $part';
    }
    return line;
  }

  late int _from = _lab.settings.openFromMinute;
  late int _to = _lab.settings.openToMinute;
  late int _limit = _lab.settings.bookingLimitMinutes;
  late int _ahead = _lab.settings.bookAheadDays;
  late final Set<int> _closed = {..._lab.settings.closedWeekdays};
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() => _busy = true);
    final saved = await runAction(
      context,
      _lab.saveSettings(
        _lab.settings.copyWith(
          name: _name.text.trim(),
          building: '',
          roomNumber: '',
          openFromMinute: _from,
          openToMinute: _to,
          bookingLimitMinutes: _limit,
          bookAheadDays: _ahead,
          closedWeekdays: _closed,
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
              _field(
                'Laboratory',
                _name,
                'e.g. Engineering Lab, Block B Level 3, B-03',
              ),
              const SizedBox(height: 8),
              const SectionHeader(title: 'Can be booked'),
              _hour('From', _from, (m) => _from = m),
              const SizedBox(height: 14),
              _hour('Until', _to, (m) => _to = m),
              const SizedBox(height: 18),
              Text('Always closed on', style: AppTheme.label(context)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (var d = 0; d < 7; d++)
                    FilterChip(
                      label: Text(LabTime.weekdayShort[d]),
                      selected: _closed.contains(d),
                      onSelected: (on) => setState(
                        () => on ? _closed.add(d) : _closed.remove(d),
                      ),
                    ),
                ],
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.event_busy_outlined),
                title: const Text('Public holidays and closed days'),
                subtitle: Text(
                  '${_lab.holidays.where((h) => h.to.compareTo(LabTime.key(LabTime.day(_lab.labNow))) >= 0).length} coming',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => HolidaysScreen.open(context),
              ),
              const SizedBox(height: 24),
              const SectionHeader(title: 'Semesters'),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.school_outlined),
                title: const Text('Semesters and their timetables'),
                subtitle: Text(
                  _lab.currentSemester == null
                      ? 'None yet'
                      : '${_lab.currentSemester!.name}: '
                            '${_lab.currentSemester!.dates}',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => SemestersScreen.open(context),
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
              const SizedBox(height: 16),
              DropdownButtonFormField<int>(
                initialValue: _ahead,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'How far ahead students and staff can book',
                ),
                items: [
                  for (final days in {
                    1,
                    2,
                    3,
                    5,
                    7,
                    14,
                    21,
                    30,
                    _ahead,
                  }.toList()..sort())
                    DropdownMenuItem(
                      value: days,
                      child: Text(
                        days == 1
                            ? 'Today and tomorrow'
                            : 'Up to $days days ahead',
                      ),
                    ),
                ],
                onChanged: (days) => setState(() => _ahead = days ?? _ahead),
              ),
              const SizedBox(height: 8),
              Hint(
                'For example 3: on Monday they can book up to Thursday; '
                'later days open one by one. Administrators can book any '
                'day. Now: up to $_ahead day${_ahead == 1 ? '' : 's'}.',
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
