import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lab_monitoring_system/models/lab_models.dart';

import 'support/example_lab.dart';
import 'widget_test.dart' show open, tapText;

void main() {
  testWidgets('students get Home, Schedule and Settings only', (tester) async {
    await open(tester, exampleLab(role: UserRole.student));
    expect(find.text('Camera'), findsNothing);
    expect(find.text('Alerts'), findsNothing);
    expect(find.text('Schedule'), findsOneWidget);
    expect(find.text('Settings'), findsOneWidget);
    // No presence sensors on Home.
    expect(find.text('Radar · people'), findsNothing);
    expect(find.text('PIR · movement'), findsNothing);
    expect(find.text('Temperature'), findsOneWidget);
  });

  testWidgets('staff still get all five', (tester) async {
    await open(tester, exampleLab(role: UserRole.technician));
    for (final tab in ['Home', 'Camera', 'Alerts', 'Schedule', 'Settings']) {
      expect(find.text(tab), findsWidgets);
    }
    expect(find.text('Radar · people'), findsOneWidget);
  });

  testWidgets("a student's Settings shows their lab", (tester) async {
    tester.view.physicalSize = const Size(412, 2600);
    await open(tester, exampleLab(role: UserRole.student));
    tester.view.physicalSize = const Size(412, 2600);
    await tapText(tester, 'Settings');
    expect(find.text('My lab'), findsOneWidget);
    expect(find.text('bookings coming'), findsOneWidget);
    expect(find.text('Lab rules'), findsOneWidget);
    expect(find.text('Report a problem'), findsOneWidget);
  });
}
