import 'package:flutter/material.dart';

import '../state/lab_state.dart';
import '../theme/app_theme.dart';
import '../widgets/ui_kit.dart';

/// Threshold configuration.
///
/// The sliders edit a local copy so the screen can be abandoned without
/// changing anything. Pressing Save writes the values into [LabState], where
/// the rest of the app reads them.
class ThresholdSettingsScreen extends StatefulWidget {
  const ThresholdSettingsScreen({super.key});

  @override
  State<ThresholdSettingsScreen> createState() =>
      _ThresholdSettingsScreenState();
}

class _ThresholdSettingsScreenState extends State<ThresholdSettingsScreen> {
  late double _warningTemp;
  late double _criticalTemp;
  late double _smokeSensitivity;
  late double _vacancyTimeout;
  late double _preparationTime;
  late double _comfortLow;
  late double _darkBelow;
  late double _brightAbove;
  bool _automaticLighting = true;
  bool _automaticCooling = true;

  bool _loaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Load the current values once. Doing this on every dependency change
    // would wipe out edits the moment anything else in the app changed.
    if (_loaded) return;
    _loaded = true;
    _readFrom(LabScope.of(context));
  }

  void _readFrom(LabState lab) {
    _warningTemp = lab.warningTemperature;
    _criticalTemp = lab.criticalTemperature;
    _smokeSensitivity = lab.smokeSensitivity;
    _vacancyTimeout = lab.vacancyTimeoutMinutes;
    _preparationTime = lab.roomPreparationMinutes;
    _comfortLow = lab.comfortLowTemperature;
    _darkBelow = lab.darkBelowLux;
    _brightAbove = lab.brightAboveLux;
  }

  void _save() {
    LabScope.of(context).saveThresholds(
      warning: _warningTemp,
      critical: _criticalTemp,
      smoke: _smokeSensitivity,
      vacancy: _vacancyTimeout,
      preparation: _preparationTime,
      comfortLow: _comfortLow,
      darkBelow: _darkBelow,
      brightAbove: _brightAbove,
    );
    showAppSnackBar(context, 'Settings saved.');
  }

  void _reset() {
    final lab = LabScope.of(context);
    lab.resetThresholds();
    setState(() {
      _readFrom(lab);
      _automaticLighting = true;
      _automaticCooling = true;
    });
    showAppSnackBar(context, 'Default thresholds restored.');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Threshold Settings'),
        actions: [
          TextButton(onPressed: _reset, child: const Text('Reset')),
          const SizedBox(width: 12),
        ],
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          children: [
            SectionCard(
              title: 'Temperature',
              children: ruledList(context, [
                _SliderRow(
                  title: 'High-temperature warning',
                  subtitle: 'An amber warning is raised above this reading.',
                  value: _warningTemp,
                  min: 20,
                  max: 35,
                  divisions: 30,
                  valueLabel: '${_warningTemp.toStringAsFixed(1)} °C',
                  onChanged: (value) => setState(() {
                    _warningTemp = value;
                    // Keep the critical limit above the warning limit.
                    if (_criticalTemp <= _warningTemp) {
                      _criticalTemp = (_warningTemp + 1).clamp(20.0, 45.0);
                    }
                  }),
                ),
                _SliderRow(
                  title: 'Cooling comfort floor',
                  subtitle:
                      'Cooling switches off again below this. The gap up to '
                      'the warning limit is what stops it cycling on and off.',
                  value: _comfortLow,
                  min: 16,
                  max: 26,
                  divisions: 20,
                  valueLabel: '${_comfortLow.toStringAsFixed(1)} °C',
                  onChanged: (value) => setState(() {
                    // The floor has to stay below the limit that turns cooling
                    // on, or the two rules contradict each other.
                    _comfortLow = value >= _warningTemp
                        ? _warningTemp - 1
                        : value;
                  }),
                ),
                _SliderRow(
                  title: 'Critical temperature',
                  subtitle:
                      'A red critical alert is raised above this reading.',
                  value: _criticalTemp,
                  min: 25,
                  max: 45,
                  divisions: 40,
                  valueLabel: '${_criticalTemp.toStringAsFixed(1)} °C',
                  onChanged: (value) => setState(() {
                    _criticalTemp = value < _warningTemp + 1
                        ? _warningTemp + 1
                        : value;
                  }),
                ),
              ]),
            ),
            const SizedBox(height: 26),
            SectionCard(
              title: 'Lighting',
              children: ruledList(context, [
                _SliderRow(
                  title: 'Switch the lamp on below',
                  subtitle: 'The room is too dark for bench work.',
                  value: _darkBelow,
                  min: 100,
                  max: 600,
                  divisions: 50,
                  valueLabel: '${_darkBelow.round()} lux',
                  onChanged: (value) => setState(() {
                    _darkBelow = value;
                    if (_brightAbove <= _darkBelow + 50) {
                      _brightAbove = (_darkBelow + 50).clamp(150.0, 1200.0);
                    }
                  }),
                ),
                _SliderRow(
                  title: 'Switch it off again above',
                  subtitle:
                      'Higher than the value above on purpose: a lamp raises '
                      'the reading that judges it, so one value would make it '
                      'flicker.',
                  value: _brightAbove,
                  min: 150,
                  max: 1200,
                  divisions: 42,
                  valueLabel: '${_brightAbove.round()} lux',
                  onChanged: (value) => setState(() {
                    _brightAbove = value < _darkBelow + 50
                        ? _darkBelow + 50
                        : value;
                  }),
                ),
              ]),
            ),
            const SizedBox(height: 26),
            SectionCard(
              title: 'Smoke detection',
              children: [
                _SliderRow(
                  title: 'Smoke alert sensitivity',
                  subtitle:
                      'A higher sensitivity raises a safety alert on a smaller '
                      'smoke reading.',
                  value: _smokeSensitivity,
                  min: 0,
                  max: 100,
                  divisions: 20,
                  valueLabel: '${_smokeSensitivity.round()}%',
                  onChanged: (value) =>
                      setState(() => _smokeSensitivity = value),
                ),
              ],
            ),
            const SizedBox(height: 26),
            SectionCard(
              title: 'Timing',
              children: ruledList(context, [
                _SliderRow(
                  title: 'Vacancy timeout',
                  subtitle:
                      'How long the room stays empty before equipment switches '
                      'off automatically.',
                  value: _vacancyTimeout,
                  min: 1,
                  max: 60,
                  divisions: 59,
                  valueLabel: '${_vacancyTimeout.round()} min',
                  onChanged: (value) => setState(() => _vacancyTimeout = value),
                ),
                _SliderRow(
                  title: 'Room preparation time',
                  subtitle:
                      'How early lighting and cooling start before a scheduled '
                      'class.',
                  value: _preparationTime,
                  min: 0,
                  max: 60,
                  divisions: 12,
                  valueLabel: '${_preparationTime.round()} min',
                  onChanged: (value) =>
                      setState(() => _preparationTime = value),
                ),
              ]),
            ),
            const SizedBox(height: 26),
            SectionCard(
              title: 'Automatic behaviour',
              children: ruledList(context, [
                _SwitchRow(
                  label: 'Automatic lighting',
                  detail: 'Lighting follows occupancy and the timetable.',
                  value: _automaticLighting,
                  onChanged: (value) =>
                      setState(() => _automaticLighting = value),
                ),
                _SwitchRow(
                  label: 'Automatic cooling',
                  detail: 'Cooling responds to temperature and occupancy.',
                  value: _automaticCooling,
                  onChanged: (value) =>
                      setState(() => _automaticCooling = value),
                ),
              ]),
            ),
            const SizedBox(height: 30),
            FilledButton(onPressed: _save, child: const Text('Save settings')),
          ],
        ),
      ),
    );
  }
}

/// A ruled slider row with the current value right-aligned above the track.
class _SliderRow extends StatelessWidget {
  const _SliderRow({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.valueLabel,
    required this.onChanged,
  });

  final String title;
  final String subtitle;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final String valueLabel;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = AppTheme.muted(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 14),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text(
                title,
                style: theme.textTheme.bodyLarge?.copyWith(
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Text(
              valueLabel,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w400,
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          subtitle,
          style: theme.textTheme.bodySmall?.copyWith(color: muted),
        ),
        Slider(
          value: value.clamp(min, max),
          min: min,
          max: max,
          divisions: divisions,
          onChanged: onChanged,
        ),
        const SizedBox(height: 6),
      ],
    );
  }
}

/// A ruled switch row matching the notification settings page.
class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.label,
    required this.detail,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final String detail;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = AppTheme.muted(context);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 13),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  detail,
                  style: theme.textTheme.bodySmall?.copyWith(color: muted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 14),
          Switch(value: value, onChanged: onChanged),
        ],
      ),
    );
  }
}
