import 'package:flutter/material.dart';

import '../state/lab_state.dart';
import '../widgets/action_feedback.dart';
import '../widgets/ui_kit.dart';

/// The two waiting times the board reads, and the alarm levels it keeps to
/// itself.
class AutomationSettingsScreen extends StatefulWidget {
  const AutomationSettingsScreen({super.key});

  @override
  State<AutomationSettingsScreen> createState() =>
      _AutomationSettingsScreenState();
}

class _AutomationSettingsScreenState extends State<AutomationSettingsScreen> {
  late final LabState _lab = LabScope.of(context);
  late double _vacancy = _lab.settings.vacancyMinutes.toDouble().clamp(1, 60);
  late double _prepare = _lab.settings.preparationMinutes.toDouble().clamp(
    0,
    60,
  );
  bool _busy = false;

  Future<void> _save() async {
    setState(() => _busy = true);
    await runAction(
      context,
      _lab.saveSettings(
        _lab.settings.copyWith(
          vacancyMinutes: _vacancy.round(),
          preparationMinutes: _prepare.round(),
        ),
      ),
      done: 'Saved. The board uses it within 5 minutes.',
    );
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Thresholds')),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
          children: [
            Text(
              'Switch off after the room is empty: ${_vacancy.round()} min',
              style: theme.textTheme.titleSmall,
            ),
            Slider(
              value: _vacancy,
              min: 1,
              max: 60,
              divisions: 59,
              semanticFormatterCallback: (v) => '${v.round()} minutes',
              onChanged: (v) => setState(() => _vacancy = v),
            ),
            const SizedBox(height: 12),
            Text(
              'Start cooling before a class or booking: ${_prepare.round()} min',
              style: theme.textTheme.titleSmall,
            ),
            Slider(
              value: _prepare,
              min: 0,
              max: 60,
              divisions: 60,
              semanticFormatterCallback: (v) => '${v.round()} minutes',
              onChanged: (v) => setState(() => _prepare = v),
            ),
            const Hint(
              'Lights do not start early. They wait for someone to come in.',
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _busy ? null : _save,
              child: Text(_busy ? 'Saving' : 'Save changes'),
            ),
            const SizedBox(height: 32),
            SectionCard(
              title: 'Alarm levels, fixed in the board',
              children: ruledList(context, const [
                DataRow2(label: 'Possible smoke', value: '> 1200 mV for 5 s'),
                DataRow2(
                  label: 'Smoke alarm',
                  value: '30 s more, or > 2000 mV for 3 s',
                ),
                DataRow2(label: 'Too hot', value: '≥ 45 °C for 10 s'),
                DataRow2(
                  label: 'Recovered',
                  value: '< 1000 mV for 60 s, and < 40 °C after heat',
                ),
                DataRow2(
                  label: 'Sensor fault',
                  value: '< 100 or > 5200 mV for 10 s',
                ),
              ]),
            ),
            const SizedBox(height: 8),
            const Hint('These cannot be changed from a phone, on purpose.'),
          ],
        ),
      ),
    );
  }
}
