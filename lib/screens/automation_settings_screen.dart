import 'dart:async';

import 'package:flutter/material.dart';

import '../data/groq_client.dart';
import '../data/reading_history.dart';
import '../logic/alarm_advice.dart';
import '../models/lab_records.dart';
import '../state/lab_state.dart';
import '../theme/app_theme.dart';
import '../widgets/action_feedback.dart';
import '../widgets/ui_kit.dart';

/// The two waiting times and the alarm levels the board reads. The alarm
/// levels move only within limits the board also keeps to.
class AutomationSettingsScreen extends StatefulWidget {
  const AutomationSettingsScreen({super.key});

  /// For tests and the layout preview: a suggestion as if the AI had just
  /// given it; null forgets it.
  static void showAdvice(AlarmAdvice? advice) =>
      _AutomationSettingsScreenState._kept = advice == null
      ? null
      : (advice, DateTime.now());

  @override
  State<AutomationSettingsScreen> createState() =>
      _AutomationSettingsScreenState();
}

/// Where the AI's suggestion stands.
enum _Ai { asking, ready, tooFew, failed }

class _AutomationSettingsScreenState extends State<AutomationSettingsScreen> {
  late final LabState _lab = LabScope.of(context);
  late double _vacancy = _lab.settings.vacancyMinutes.toDouble().clamp(1, 60);
  late double _prepare = _lab.settings.preparationMinutes.toDouble().clamp(
    0,
    60,
  );
  late double _smoke = _lab.settings.smokeAlarmMv.toDouble();
  late double _heat = _lab.settings.heatAlarmC.toDouble();
  // No longer shown: the saved value is kept as it is.
  late final double _rise = _lab.settings.gasRiseMv.toDouble();
  bool _busy = false;

  /// One suggestion an hour is plenty: a day of readings is many reads.
  static (AlarmAdvice, DateTime)? _kept;
  AlarmAdvice? _advice;
  _Ai _ai = _Ai.asking;

  @override
  void initState() {
    super.initState();
    _suggest();
  }

  /// Suggestions from the last day of readings: the AI's when it can, the
  /// program's own otherwise. Shown once, under the levels; nothing changes
  /// until someone taps Use, nothing is saved until Save.
  Future<void> _suggest() async {
    final kept = _kept;
    if (kept != null &&
        DateTime.now().difference(kept.$2) < const Duration(hours: 1)) {
      _advice = kept.$1;
      _ai = _Ai.ready;
      return;
    }
    AlarmAdvice? advice;
    var state = _Ai.failed;
    try {
      final readings = await loadReadings(
        since: DateTime.now().subtract(const Duration(hours: 24)),
      );
      final stats = AlarmStats.from(readings);
      if (stats == null) {
        state = _Ai.tooFew;
      } else {
        try {
          if (!GroqClient.configured) throw const GroqException('');
          advice = AlarmAdvice.parse(
            // Not worth a long wait: the program has its own suggestion.
            await GroqClient()
                .askForJson(AlarmAdvice.prompt(stats, _lab.settings))
                .timeout(const Duration(seconds: 15)),
            stats,
          );
          if (advice.why.isEmpty) advice = AlarmAdvice.fromStats(stats);
        } on GroqException {
          advice = AlarmAdvice.fromStats(stats);
        } on FormatException {
          advice = AlarmAdvice.fromStats(stats);
        } on TimeoutException {
          advice = AlarmAdvice.fromStats(stats);
        }
        state = _Ai.ready;
        _kept = (advice, DateTime.now());
      }
    } catch (error) {
      debugPrint('Readings not loaded: $error');
    }
    if (!mounted) return;
    setState(() {
      _advice = advice;
      _ai = state;
    });
  }

  void _use(AlarmAdvice advice) {
    setState(() {
      _smoke = advice.levelMv.toDouble();
      _heat = advice.heatC.toDouble();
    });
    showMessage(
      ScaffoldMessenger.of(context),
      'Levels set. Press Save to keep them.',
    );
  }

  void _why() => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _WhySheet(advice: _advice),
  );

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
          gasRiseMv: _rise.round(),
        ),
      ),
      done: 'Saved. The board uses it within 5 minutes.',
    );
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final advice = _advice;

    return Scaffold(
      appBar: AppBar(title: const Text('Thresholds')),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
          children: [
            _Level(
              title: 'Switch off after the room is empty',
              value: '${_vacancy.round()} min',
              slider: Slider(
                value: _vacancy,
                min: 1,
                max: 60,
                divisions: 59,
                semanticFormatterCallback: (v) => '${v.round()} minutes',
                onChanged: (v) => setState(() => _vacancy = v),
              ),
            ),
            _Level(
              title: 'Start cooling before a class',
              value: '${_prepare.round()} min',
              slider: Slider(
                value: _prepare,
                min: 0,
                max: 60,
                divisions: 60,
                semanticFormatterCallback: (v) => '${v.round()} minutes',
                onChanged: (v) => setState(() => _prepare = v),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Alarm levels',
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  onPressed: _why,
                  tooltip: 'What these mean',
                  icon: const Icon(Icons.info_outline),
                ),
              ],
            ),
            const SizedBox(height: 8),
            _GasLevels(
              highMv: _smoke,
              onChanged: (v) => setState(() => _smoke = v),
            ),
            _Level(
              title: 'Too hot at',
              value: '${_heat.round()} °C',
              slider: Slider(
                value: _heat,
                min: LabSettings.heatAlarmMinC.toDouble(),
                max: LabSettings.heatAlarmMaxC.toDouble(),
                divisions:
                    LabSettings.heatAlarmMaxC - LabSettings.heatAlarmMinC,
                semanticFormatterCallback: (v) => '${v.round()} degrees',
                onChanged: (v) => setState(() => _heat = v),
              ),
            ),
            _Suggestion(
              state: _ai,
              advice: advice,
              highMv: _smoke.round(),
              heatC: _heat.round(),
              onUse: _use,
              onRetry: () {
                setState(() => _ai = _Ai.asking);
                _suggest();
              },
            ),
            const SizedBox(height: 16),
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

/// One setting: its name and value on one line, and the slider.
class _Level extends StatelessWidget {
  const _Level({
    required this.title,
    required this.value,
    required this.slider,
  });

  final String title, value;
  final Widget slider;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(title, style: theme.textTheme.titleSmall)),
              Text(
                value,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          slider,
        ],
      ),
    );
  }
}

/// The three gas levels side by side, and the one slider that moves them
/// together.
class _GasLevels extends StatelessWidget {
  const _GasLevels({required this.highMv, required this.onChanged});

  final double highMv;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final high = highMv.round();
    Widget level(String name, int mv, Color colour) => Expanded(
      child: MergeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              height: 4,
              decoration: BoxDecoration(
                color: colour,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 8),
            Text(name, style: AppTheme.label(context)),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                '$mv mV',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Gas above', style: theme.textTheme.titleSmall),
          const SizedBox(height: 10),
          Row(
            children: [
              level(
                'Low',
                high - LabSettings.lowBelowHighMv,
                dark ? const Color(0xFFFACC15) : const Color(0xFFE0A100),
              ),
              const SizedBox(width: 8),
              level(
                'Medium',
                high - LabSettings.mediumBelowHighMv,
                dark ? const Color(0xFFE8833A) : const Color(0xFFC2570C),
              ),
              const SizedBox(width: 8),
              level(
                'High',
                high,
                dark ? const Color(0xFFEF5350) : AppTheme.dangerRed,
              ),
            ],
          ),
          const SizedBox(height: 4),
          Slider(
            value: highMv,
            min: LabSettings.smokeAlarmMinMv.toDouble(),
            max: LabSettings.smokeAlarmMaxMv.toDouble(),
            divisions:
                (LabSettings.smokeAlarmMaxMv - LabSettings.smokeAlarmMinMv) ~/
                50,
            semanticFormatterCallback: (v) =>
                'Low above ${v.round() - LabSettings.lowBelowHighMv} '
                'millivolts',
            onChanged: onChanged,
          ),
          if (high > 2000)
            Text(
              'Set this high, real gas may be missed.',
              style: AppTheme.label(context)
                  .copyWith(color: theme.colorScheme.error),
            ),
        ],
      ),
    );
  }
}

/// What the AI suggests, said once for all the levels. It sits under the
/// sliders, so it never moves one that is being dragged.
class _Suggestion extends StatelessWidget {
  const _Suggestion({
    required this.state,
    required this.advice,
    required this.highMv,
    required this.heatC,
    required this.onUse,
    required this.onRetry,
  });

  final VoidCallback onRetry;
  final _Ai state;
  final AlarmAdvice? advice;
  final int highMv, heatC;
  final ValueChanged<AlarmAdvice> onUse;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    Widget quiet(Widget icon, String text) => ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Row(
        children: [
          SizedBox.square(dimension: 20, child: icon),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: AppTheme.label(context))),
        ],
      ),
    );
    final muted = AppTheme.muted(context);
    if (state == _Ai.asking) {
      return quiet(
        const CircularProgressIndicator(strokeWidth: 2),
        'AI is checking the last day of readings',
      );
    }
    if (state == _Ai.tooFew) {
      return quiet(
        Icon(Icons.auto_awesome, size: 20, color: muted),
        'A suggestion needs 30 minutes of readings from the last day. Demo '
        'mode does not count.',
      );
    }
    if (state == _Ai.failed) {
      return Row(
        children: [
          Expanded(
            child: quiet(
              Icon(Icons.cloud_off_outlined, size: 20, color: muted),
              'No suggestion: the readings could not be loaded.',
            ),
          ),
          TextButton(onPressed: onRetry, child: const Text('Try again')),
        ],
      );
    }
    final advice = this.advice;
    if (advice == null) return const SizedBox.shrink();
    // Only what would change; Medium and High follow Low.
    final changes = [
      if (advice.levelMv != highMv) 'Low above ${advice.lowMv} mV',
      if (advice.heatC != heatC) 'Too hot at ${advice.heatC} °C',
    ];
    if (changes.isEmpty) {
      return quiet(
        Icon(Icons.check_circle_outline, size: 20, color: muted),
        advice.byAi
            ? 'Same as the AI suggestion'
            : 'Same as the suggested levels',
      );
    }
    final ink = scheme.onPrimaryContainer;
    return Container(
      constraints: const BoxConstraints(minHeight: 56),
      padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
      decoration: BoxDecoration(
        color: scheme.primaryContainer,
        borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
      ),
      child: Row(
        children: [
          Icon(Icons.auto_awesome, size: 20, color: ink),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  advice.byAi ? 'AI suggests' : 'Suggested from the readings',
                  style: theme.textTheme.bodySmall?.copyWith(color: ink),
                ),
                for (final change in changes)
                  Text(
                    change,
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: ink,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
              ],
            ),
          ),
          TextButton(
            onPressed: () => onUse(advice),
            style: TextButton.styleFrom(foregroundColor: ink),
            child: const Text('Use'),
          ),
        ],
      ),
    );
  }
}

/// What each level means, and why the AI suggests its values.
class _WhySheet extends StatelessWidget {
  const _WhySheet({required this.advice});

  final AlarmAdvice? advice;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final a = advice;
    String? why(int i) => a != null && i < a.why.length ? a.why[i] : null;
    Widget row(IconData icon, String title, String meaning, String? reason) =>
        Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: theme.colorScheme.primary),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(meaning),
                    if (reason != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          'AI: $reason',
                          style: AppTheme.label(context),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
    return SheetBody(
      title: 'What these mean',
      children: [
        row(
          Icons.air,
          'Gas levels',
          'Low is shown in the app only. Medium tells the technicians. High '
              'for 30 seconds, or Medium left for 10 minutes, tells everybody. '
              'Low and Medium close by themselves once the air is normal; '
              'High waits for a technician. Medium is 200 mV above Low and '
              'High is 500 mV above Low.',
          why(1),
        ),
        row(
          Icons.thermostat,
          'Too hot at',
          'Too hot for 10 seconds is High at once.',
          why(2),
        ),
        Hint(
          a == null
              ? 'The AI looks at the last day of readings and suggests '
                    'the levels. Tap Use to set them.'
              : a.byAi
              ? 'Checked by the app: Low stays above ordinary readings.'
              : 'The AI could not answer, so the app worked these out.',
        ),
      ],
    );
  }
}
