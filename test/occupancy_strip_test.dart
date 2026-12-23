import 'package:flutter_test/flutter_test.dart';
import 'package:lab_monitoring_system/widgets/occupancy_strip.dart';

void main() {
  test('the strip covers every record and the time now', () {
    // Opening hours only, when everything is inside them.
    expect(stripRange({600: true}, openFrom: 480, openTo: 1200, now: 700), (
      480,
      1200,
    ));
    // Just after midnight, with the minutes since then.
    expect(
      stripRange({5: true, 30: false}, openFrom: 480, openTo: 1200, now: 37),
      (0, 1200),
    );
    // A late evening.
    expect(stripRange({1390: true}, openFrom: 480, openTo: 1200, now: 1395), (
      480,
      1440,
    ));
  });
}
