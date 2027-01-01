import 'package:flutter_test/flutter_test.dart';
import 'package:lab_monitoring_system/logic/alarm_advice.dart';
import 'package:lab_monitoring_system/models/device_reading.dart';
import 'package:lab_monitoring_system/models/lab_records.dart';

// A day of minute records: gas around 230 mV, wobbling up to 290.
List<DeviceReading> day() => [
  for (var i = 0; i < 1440; i++)
    DeviceReading(
      temperatureC: 24 + (i % 120) / 40,
      humidityPercent: 60,
      lightLux: null,
      pirMotion: false,
      radarPresent: false,
      smokeMilliVolts: 230 + (i % 7) * 10,
      recordedAt: DateTime(2026, 12, 3).add(Duration(minutes: i)),
    ),
];

void main() {
  test('the day in numbers', () {
    final s = AlarmStats.from(day())!;
    expect(s.gasNormal, 260);
    expect(s.gasMax, 290);
    expect(s.gasWobble, inInclusiveRange(20, 30));
    expect(s.tempMax, closeTo(26.98, 0.05));
  });

  test('too few records: no advice yet', () {
    expect(AlarmStats.from(day().take(10).toList()), isNull);
  });

  test("the AI's words are kept, but never a less safe or a silly value", () {
    final s = AlarmStats.from(day())!;
    final a = AlarmAdvice.parse(
      '{"riseMv": 5000, "levelMv": 300, "heatC": 20, '
      '"why": ["Rise reason", "Level reason", "Heat reason"]}',
      s,
    );
    expect(a.byAi, isTrue);
    expect(a.riseMv, LabSettings.gasRiseMaxMv);
    // Low never under what the room reads on an ordinary day.
    expect(a.lowMv, greaterThan(s.gasHigh));
    expect(a.levelMv, greaterThanOrEqualTo(LabSettings.smokeAlarmMinMv));
    expect(a.heatC, greaterThanOrEqualTo(LabSettings.heatAdviceMinC));
    expect(a.why, ['Rise reason', 'Level reason', 'Heat reason']);
  });

  test('Low stays above clean air, and one gas test does not move it', () {
    // This lab, 2026-12-22: clean air about 700 mV, then a lighter test.
    final lab = [
      for (final r in day())
        DeviceReading(
          temperatureC: r.temperatureC,
          humidityPercent: 60,
          lightLux: null,
          pirMotion: false,
          radarPresent: false,
          smokeMilliVolts: r.recordedAt.hour == 14 && r.recordedAt.minute < 10
              ? 2400
              : 690 + r.recordedAt.minute % 3 * 10,
          recordedAt: r.recordedAt,
        ),
    ];
    final s = AlarmStats.from(lab)!;
    expect(s.gasMax, 2400);
    final a = AlarmAdvice.parse('{"levelMv":900,"heatC":45}', s);
    expect((a.lowMv, a.mediumMv, a.levelMv), (800, 1000, 1300));
    expect(AlarmAdvice.fromStats(s).levelMv, 1300);
  });

  test('a rise smaller than the daily wobble is raised to twice it', () {
    final wobbly = [
      for (final r in day())
        DeviceReading(
          temperatureC: r.temperatureC,
          humidityPercent: 60,
          lightLux: null,
          pirMotion: false,
          radarPresent: false,
          smokeMilliVolts: 200 + (r.recordedAt.minute % 10) * 30,
          recordedAt: r.recordedAt,
        ),
    ];
    final s = AlarmStats.from(wobbly)!;
    final a = AlarmAdvice.parse('{"riseMv":100,"levelMv":1200,"heatC":45}', s);
    expect(a.riseMv, greaterThanOrEqualTo(s.gasWobble * 2));
  });

  test('without the AI, the program suggests and explains', () {
    final a = AlarmAdvice.fromStats(AlarmStats.from(day())!);
    expect(a.byAi, isFalse);
    expect(a.riseMv, inInclusiveRange(150, 400));
    expect(a.why, hasLength(3));
    expect(a.why.first, contains('Normal for this room is about 260 mV'));
  });

  test('the prompt carries the numbers and asks for JSON', () {
    final p = AlarmAdvice.prompt(AlarmStats.from(day())!, const LabSettings());
    expect(p, contains('normal (middle) 260 mV'));
    expect(p, contains('Answer with JSON only'));
  });
}
