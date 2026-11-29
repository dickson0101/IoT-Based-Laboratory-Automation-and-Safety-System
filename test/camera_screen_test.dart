import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lab_monitoring_system/models/lab_records.dart';
import 'package:lab_monitoring_system/screens/camera_screen.dart';
import 'package:lab_monitoring_system/state/lab_state.dart';

import 'support/example_lab.dart';

// A 1x1 PNG: enough for Image.memory.
final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
);

// As in the app: the lab's state above the navigator.
Widget host(LabState lab) => LabScope(
  state: lab,
  child: const MaterialApp(home: CameraScreen()),
);

void main() {
  testWidgets('the camera page: picture, people today, kept photos', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 3200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final lab = exampleLab()
      ..applyPhoto(
        CameraPhoto(
          bytes: _png,
          takenAt: exampleNow.subtract(const Duration(minutes: 1)),
        ),
      );
    await tester.pumpWidget(host(lab));
    await tester.pumpAndSettle();
    expect(find.text('Tap to enlarge'), findsOneWidget);
    expect(find.text('People in the room today'), findsOneWidget);
    expect(find.text('Last alarm photo'), findsOneWidget);
    expect(find.text('No alarm photo yet.'), findsOneWidget);
    expect(find.text('Closing check'), findsOneWidget);
    // The repeated readings and notes are gone.
    expect(find.text('About this camera'), findsNothing);
    expect(find.text('What does AI see?'), findsNothing);
  });

  testWidgets('enlarged: readings in the corner, close to go back', (
    tester,
  ) async {
    final lab = exampleLab()
      ..applyPhoto(CameraPhoto(bytes: _png, takenAt: exampleNow));
    await tester.pumpWidget(host(lab));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tap to enlarge'));
    await tester.pumpAndSettle();
    expect(find.textContaining('28.4 °C'), findsOneWidget);
    expect(find.byTooltip('Close'), findsOneWidget);
    expect(find.byTooltip('Upright'), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Tap to enlarge'), findsOneWidget);
  });

  testWidgets('with no picture yet, nothing can be enlarged', (tester) async {
    await tester.pumpWidget(host(exampleLab()..applyPhoto(null)));
    await tester.pumpAndSettle();
    expect(find.text('Tap to enlarge'), findsNothing);
  });
}
