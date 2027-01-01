import '../models/device_reading.dart';
import '../models/lab_records.dart';
import 'json_answer.dart';

/// What the gas and temperature readings of a stretch of time looked like:
/// the numbers an alarm level is chosen from.
class AlarmStats {
  const AlarmStats({
    required this.count,
    required this.gasNormal,
    required this.gasHigh,
    required this.gasMax,
    required this.tempNormal,
    required this.tempMax,
  });

  /// How many minute records it is from.
  final int count;

  /// The middle gas reading, the one 95 in 100 stay under, and the highest.
  final int gasNormal, gasHigh, gasMax;

  /// The middle temperature and the highest; null without readings.
  final double? tempNormal, tempMax;

  /// How much the gas reading wobbles on an ordinary day.
  int get gasWobble => gasHigh - gasNormal;

  static AlarmStats? from(List<DeviceReading> readings) {
    final gas = [
      for (final r in readings)
        if (!r.demo && r.smokeMilliVolts >= 100) r.smokeMilliVolts,
    ]..sort();
    if (gas.length < 30) return null;
    final temps = [
      for (final r in readings)
        if (!r.demo) ?r.temperatureC,
    ]..sort();
    int at(List<int> v, double share) => v[((v.length - 1) * share).round()];
    return AlarmStats(
      count: gas.length,
      gasNormal: at(gas, 0.5),
      gasHigh: at(gas, 0.95),
      gasMax: gas.last,
      tempNormal: temps.isEmpty ? null : temps[temps.length ~/ 2],
      tempMax: temps.isEmpty ? null : temps.last,
    );
  }
}

/// Suggested alarm levels, each with why, in words for someone without a
/// background in sensors.
class AlarmAdvice {
  const AlarmAdvice({
    required this.riseMv,
    required this.levelMv,
    required this.heatC,
    required this.why,
    this.byAi = false,
  });

  /// The High gas level (Medium and Low follow from it) and too hot.
  /// [riseMv] is no longer asked for or used (2026-12-22).
  final int riseMv, levelMv, heatC;

  int get lowMv => levelMv - LabSettings.lowBelowHighMv;
  int get mediumMv => levelMv - LabSettings.mediumBelowHighMv;

  /// One short reason a line, in plain words.
  final List<String> why;
  final bool byAi;

  /// Whatever the AI says: Low stays above what the room reads on an ordinary
  /// day, so it does not show for nothing, and every level stays inside the
  /// board's own limits. The day's highest reading does not count: it may be
  /// a test or a real leak.
  AlarmAdvice kept(AlarmStats s) {
    final rise = riseMv.clamp(
      (s.gasWobble * 2).clamp(
        LabSettings.gasRiseMinMv,
        LabSettings.gasRiseMaxMv,
      ),
      LabSettings.gasRiseMaxMv,
    );
    final level = levelMv.clamp(
      _fifty(s.gasHigh + 50 + LabSettings.lowBelowHighMv)
          .clamp(LabSettings.smokeAlarmMinMv, _maxLevelMv),
      _maxLevelMv,
    );
    final floorHeat = s.tempMax == null
        ? LabSettings.heatAdviceMinC
        : (s.tempMax! + 5).ceil();
    final heat = heatC.clamp(
      floorHeat.clamp(LabSettings.heatAdviceMinC, LabSettings.heatAlarmMaxC),
      LabSettings.heatAlarmMaxC,
    );
    return AlarmAdvice(
      riseMv: rise,
      levelMv: level,
      heatC: heat,
      why: why,
      byAi: byAi,
    );
  }

  /// The AI never suggests more than this; an administrator may go higher.
  static const int _maxLevelMv = 2000;

  /// Up to the next 50, the slider's step.
  static int _fifty(int mv) => (mv / 50).ceil() * 50;

  /// Worked out by the program alone, for when the AI cannot answer.
  static AlarmAdvice fromStats(AlarmStats s) => AlarmAdvice(
    riseMv: ((s.gasWobble * 3).clamp(150, 400) / 50).round() * 50,
    levelMv: 1200,
    heatC: 45,
    why: [
      'Normal for this room is about ${s.gasNormal} mV.',
      'On an ordinary day the reading stays under ${s.gasHigh} mV, so Low '
          'starts above that. Medium and High are clearly stronger gas.',
      'Too hot at 45 °C: well above a normal room'
          '${s.tempMax == null ? '' : ' (highest here: ${s.tempMax!.toStringAsFixed(1)} °C)'}.',
    ],
  ).kept(s);

  static String prompt(AlarmStats s, LabSettings now) =>
      '''
You help the staff of a university laboratory set the alarm levels of their gas and heat alarm. They are not engineers: explain in plain, short English.

The board has an MQ-2 gas sensor (readings in millivolts, 0 to 5000; clean air on this board is usually 150 to 500 mV) and a temperature sensor. Gas has three levels by how strong the reading is. High is one number, levelMv. Medium starts ${LabSettings.mediumBelowHighMv} mV below it and Low ${LabSettings.lowBelowHighMv} mV below it. Low is only shown, Medium tells the technicians, High tells everybody.

The last ${s.count} minutes of readings:
- gas: normal (middle) ${s.gasNormal} mV, 95 in 100 readings under ${s.gasHigh} mV, highest ${s.gasMax} mV (this may have been a test or a real leak, so do not choose the level from it)
- temperature: normal ${s.tempNormal?.toStringAsFixed(1) ?? 'unknown'} °C, highest ${s.tempMax?.toStringAsFixed(1) ?? 'unknown'} °C
Now set: Low ${now.gasLowMv} mV, Medium ${now.gasMediumMv} mV, High ${now.smokeAlarmMv} mV, too hot at ${now.heatAlarmC} °C.

Suggest levelMv (900 to 2000, in steps of 50: Low must stay a little above the ordinary readings, so clean air never shows as gas) and heatC (35 to 50). Safety first: when unsure, choose the more sensitive value.
Answer with JSON only:
{"levelMv":1200,"heatC":45,"why":["one sentence on what is normal here","one for the gas levels","one for the heat"]}''';

  /// Reads the AI's answer, then keeps it within safe bounds.
  static AlarmAdvice parse(String answer, AlarmStats s) {
    final json = jsonInAnswer(answer);
    if (json is! Map) throw const FormatException('Not an object');
    int number(Object? v, int fallback) =>
        v is num ? v.round() : int.tryParse('$v') ?? fallback;
    final why = json['why'];
    return AlarmAdvice(
      riseMv: number(json['riseMv'], 250),
      levelMv: number(json['levelMv'], 1200),
      heatC: number(json['heatC'], 45),
      why: [
        if (why is List)
          for (final w in why)
            if ('$w'.trim().isNotEmpty) '$w'.trim(),
      ],
      byAi: true,
    ).kept(s);
  }
}
