import '../models/lab_models.dart';

/// One thing the score looked at, and what it cost.
class ScoreFactor {
  const ScoreFactor({
    required this.label,
    required this.reading,
    required this.penalty,
    required this.note,
  });

  final String label;

  /// The value as shown to a person, e.g. "24.8 °C".
  final String reading;

  /// Points subtracted, 0 when this factor is fine.
  final int penalty;

  /// Why those points were lost, or why none were.
  final String note;

  bool get isIdeal => penalty == 0;
}

/// A single 0-100 figure for how good the room is to work in right now.
///
/// One number cannot be trusted unless you can see how it was reached, so the
/// score always carries the factors that produced it. Every rule below is a
/// subtraction from 100 — nothing earns points back, because a room cannot be
/// better than fine.
class EnvironmentScore {
  const EnvironmentScore({required this.value, required this.factors});

  /// 0-100, where 100 means every reading sits in its comfortable band.
  final int value;

  final List<ScoreFactor> factors;

  StatusLevel get level {
    if (value >= 80) return StatusLevel.normal;
    if (value >= 55) return StatusLevel.warning;
    return StatusLevel.critical;
  }

  String get label {
    if (value >= 90) return 'Excellent';
    if (value >= 80) return 'Good';
    if (value >= 55) return 'Fair';
    if (value >= 30) return 'Poor';
    return 'Unsafe';
  }

  /// The factors actually costing points, worst first.
  List<ScoreFactor> get problems {
    final hits = factors.where((f) => !f.isIdeal).toList()
      ..sort((a, b) => b.penalty.compareTo(a.penalty));
    return hits;
  }

  /// Computes the score from the current readings.
  ///
  /// Smoke is not a scored factor but a floor: a room with smoke in it is
  /// unsafe whatever its temperature, so it caps the total rather than
  /// nudging it.
  static EnvironmentScore from({
    required double temperatureC,
    required double warningTemperature,
    required double criticalTemperature,
    required double humidityPercent,
    required int lightLux,
    required bool smokeDetected,
    required bool occupied,
  }) {
    final factors = <ScoreFactor>[];
    var score = 100;

    // --- temperature ---
    final int tempPenalty;
    final String tempNote;
    if (temperatureC >= criticalTemperature) {
      tempPenalty = 45;
      tempNote =
          'At or above the ${criticalTemperature.toStringAsFixed(0)} °C '
          'critical limit';
    } else if (temperatureC >= warningTemperature) {
      // Scaled across the warning band, so 28.1 and 31.9 are not the same.
      final into =
          (temperatureC - warningTemperature) /
          (criticalTemperature - warningTemperature);
      tempPenalty = 15 + (into.clamp(0.0, 1.0) * 20).round();
      tempNote =
          'Above the ${warningTemperature.toStringAsFixed(0)} °C warning '
          'limit';
    } else if (temperatureC < 18) {
      tempPenalty = 12;
      tempNote = 'Colder than comfortable for lab work';
    } else {
      tempPenalty = 0;
      tempNote = 'Within the comfortable band';
    }
    score -= tempPenalty;
    factors.add(
      ScoreFactor(
        label: 'Temperature',
        reading: '${temperatureC.toStringAsFixed(1)} °C',
        penalty: tempPenalty,
        note: tempNote,
      ),
    );

    // --- humidity ---
    final int humidityPenalty;
    final String humidityNote;
    if (humidityPercent > 70) {
      humidityPenalty = 15;
      humidityNote = 'Humid enough to affect equipment';
    } else if (humidityPercent < 30) {
      humidityPenalty = 10;
      humidityNote = 'Dry enough to raise static risk';
    } else {
      humidityPenalty = 0;
      humidityNote = 'Comfortable range, 30-70%';
    }
    score -= humidityPenalty;
    factors.add(
      ScoreFactor(
        label: 'Humidity',
        reading: '${humidityPercent.toStringAsFixed(0)} %',
        penalty: humidityPenalty,
        note: humidityNote,
      ),
    );

    // --- light ---
    // Only counted while somebody is in the room: a dark empty lab is the
    // system working, not a problem.
    final int lightPenalty;
    final String lightNote;
    if (!occupied) {
      lightPenalty = 0;
      lightNote = 'Not scored while the room is empty';
    } else if (lightLux < 300) {
      lightPenalty = 12;
      lightNote = 'Below the 300 lux needed for bench work';
    } else {
      lightPenalty = 0;
      lightNote = 'Adequate for bench work';
    }
    score -= lightPenalty;
    factors.add(
      ScoreFactor(
        label: 'Light',
        reading: '$lightLux lux',
        penalty: lightPenalty,
        note: lightNote,
      ),
    );

    // --- smoke, as a cap rather than a subtraction ---
    if (smokeDetected) {
      score = score > 10 ? 10 : score;
    }
    factors.add(
      ScoreFactor(
        label: 'Smoke',
        reading: smokeDetected ? 'Detected' : 'Clear',
        penalty: smokeDetected ? 100 : 0,
        note: smokeDetected
            ? 'Caps the score: the room is unsafe regardless of everything else'
            : 'No smoke detected',
      ),
    );

    return EnvironmentScore(value: score.clamp(0, 100), factors: factors);
  }
}
