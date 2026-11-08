// Checks every screen for render overflow at the two target phone sizes.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:lab_monitoring_system/main.dart';

import 'package:lab_monitoring_system/widgets/camera_view.dart';

import 'fake_auth.dart';

const _sizes = <String, Size>{
  '360x800': Size(360, 800),
  '412x915': Size(412, 915),
};

Future<void> _setSize(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

/// Advances past the splash screen without relying on pumpAndSettle,
/// which never settles while the dashboard's periodic clock is running.
Future<void> _passSplash(WidgetTester tester) async {
  await tester.pumpWidget(SmartLabApp(auth: FakeAuth()));
  await tester.pump(const Duration(milliseconds: 2200));
  await tester.pump(const Duration(milliseconds: 400));
  await fillSignInForm(tester);
}

Future<void> _enterApp(WidgetTester tester) async {
  await _passSplash(tester);
  // The header can push the button below the fold on a short viewport.
  await tester.ensureVisible(find.widgetWithText(FilledButton, 'Sign in'));
  await tester.pump();
  await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pump(const Duration(milliseconds: 400));
  await dismissAlertInterrupt(tester);
}

/// The timetable is the Schedule tab.
Future<void> openTimetable(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Schedule'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

/// Clears the critical-alert dialog the shell raises on launch.
///
/// The seeded data contains an unacknowledged smoke alert, and the app is
/// meant to interrupt for exactly that, so tests dismiss it before driving
/// the UI underneath.
Future<void> dismissAlertInterrupt(WidgetTester tester) async {
  final dismiss = find.widgetWithText(TextButton, 'Not now');
  if (dismiss.evaluate().isEmpty) return;
  await tester.tap(dismiss);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  for (final entry in _sizes.entries) {
    group('at ${entry.key}', () {
      testWidgets('splash and login render without overflow', (tester) async {
        await _setSize(tester, entry.value);
        await _passSplash(tester);
      });

      testWidgets('all five main tabs render without overflow', (tester) async {
        await _setSize(tester, entry.value);
        await _enterApp(tester);

        for (final tab in ['Control', 'Alerts', 'Schedule', 'Settings']) {
          await tester.tap(find.byTooltip(tab));
          await tester.pump(const Duration(milliseconds: 400));
        }
      });

      testWidgets('Camera page renders without overflow', (tester) async {
        await _setSize(tester, entry.value);
        await _enterApp(tester);
        // The camera is reached from its card on Home.
        await tester.scrollUntilVisible(
          find.byType(CameraSurface).first,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pump();
        await tester.tap(find.byType(CameraSurface).first);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        // Scroll the whole page to surface any overflow further down.
        await tester.drag(find.byType(ListView).last, const Offset(0, -1200));
        await tester.pump(const Duration(milliseconds: 400));
      });

      testWidgets('More sub-pages render without overflow', (tester) async {
        await _setSize(tester, entry.value);
        await _enterApp(tester);
        await tester.tap(find.byTooltip('Settings'));
        await tester.pump(const Duration(milliseconds: 400));

        // In menu order, top to bottom, since the scroll only goes down.
        for (final page in [
          'Laboratory Information',
          'History and Logs',
          'Threshold Settings',
          'Notification Settings',
        ]) {
          // Tiles lower down the menu need scrolling into view at 360 px.
          await tester.scrollUntilVisible(
            find.text(page),
            120,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pump(const Duration(milliseconds: 400));
          await tester.tap(find.text(page));
          await tester.pump(const Duration(milliseconds: 400));
          // Scroll the whole page to surface any overflow further down.
          await tester.drag(find.byType(ListView).last, const Offset(0, -1200));
          await tester.pump(const Duration(milliseconds: 400));
          await tester.tap(find.byTooltip('Back'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 600));
        }
      });

      testWidgets('alert detail sheet renders without overflow', (
        tester,
      ) async {
        await _setSize(tester, entry.value);
        await _enterApp(tester);
        await tester.tap(find.byTooltip('Alerts'));
        await tester.pump(const Duration(milliseconds: 400));

        // Tapping a card opens its details.
        await tester.tap(find.text('Smoke detected').first);
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text('Close'), findsOneWidget);
      });

      testWidgets('add schedule sheet renders without overflow', (
        tester,
      ) async {
        await _setSize(tester, entry.value);
        await _enterApp(tester);
        await openTimetable(tester);

        await tester.tap(
          find.widgetWithText(FloatingActionButton, 'Add class'),
        );
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text('Add class'), findsWidgets);
      });
    });
  }
}
