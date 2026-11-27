import 'package:flutter/material.dart';

import '../models/lab_records.dart';
import '../state/lab_state.dart';
import '../widgets/action_feedback.dart';

/// The two waiting times and the two alarm levels the board reads. The alarm
/// levels move only within limits the board also keeps to.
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
  late double _smoke = _lab.settings.smokeAlarmMv.toDouble();
  late double _heat = _lab.settings.heatAlarmC.toDouble();
  bool _busy = false;

  Future<void> _save() async {
    setState(() => _busy = true);
    await runAction(
      context,
      _lab.saveSettings(
        _lab.settings.copyWith(
          vacancyMinutes: _vacancy.round(),
          preparationMinutes: _prepare.round(),
          smokeAlarmMv: _smoke.round(),
          heatAlarmC: _heat.round(),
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
            const SizedBox(height: 28),
            Text('Alarm levels', style: theme.textTheme.titleMedium),
            const SizedBox(height: 4),
            const Hint(
              'Only within safe limits, so an alarm can never be switched '
              'off from here.',
            ),
            const SizedBox(height: 16),
            Text(
              'Smoke alarm above: ${_smoke.round()} mV',
              style: theme.textTheme.titleSmall,
            ),
            Slider(
              value: _smoke,
              min: LabSettings.smokeAlarmMinMv.toDouble(),
              max: LabSettings.smokeAlarmMaxMv.toDouble(),
              divisions:
                  (LabSettings.smokeAlarmMaxMv - LabSettings.smokeAlarmMinMv) ~/
                  50,
              semanticFormatterCallback: (v) => '${v.round()} millivolts',
              onChanged: (v) => setState(() => _smoke = v),
            ),
            Hint(
              'Clean air reads about 500 to 600 mV. Above ${_smoke.round()} mV '
              'for 5 seconds is possible smoke; 30 seconds more, or above '
              '${_smoke.round() + 800} mV, is the alarm.',
            ),
            const SizedBox(height: 16),
            Text(
              'Too hot at: ${_heat.round()} °C',
              style: theme.textTheme.titleSmall,
            ),
            Slider(
              value: _heat,
              min: LabSettings.heatAlarmMinC.toDouble(),
              max: LabSettings.heatAlarmMaxC.toDouble(),
              divisions: LabSettings.heatAlarmMaxC - LabSettings.heatAlarmMinC,
              semanticFormatterCallback: (v) => '${v.round()} degrees',
              onChanged: (v) => setState(() => _heat = v),
            ),
            Hint(
              'The alarm sounds after 10 seconds at ${_heat.round()} °C and '
              'clears below ${_heat.round() - 5} °C. 28 to 30 °C is normal here.',
            ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: _busy ? null : _save,
              child: Text(_busy ? 'Saving' : 'Save changes'),
            ),
          ],
        ),
      ),
    );
  }
}
