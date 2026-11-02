// Behaviour tests for the Smart Lab Administrator app.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:lab_monitoring_system/main.dart';

import 'fake_auth.dart';
import 'package:lab_monitoring_system/widgets/ui_kit.dart';
import 'package:lab_monitoring_system/screens/dashboard_screen.dart';
import 'package:lab_monitoring_system/screens/login_screen.dart';
import 'package:lab_monitoring_system/screens/main_shell.dart';

/// Advances past the splash screen without relying on pumpAndSettle,
/// which never settles while the dashboard's periodic clock is running.
Future<void> passSplash(WidgetTester tester) async {
  await tester.pumpWidget(SmartLabApp(auth: FakeAuth()));
  await tester.pump(const Duration(milliseconds: 2200));
  await tester.pump(const Duration(milliseconds: 400));
  await fillSignInForm(tester);
}

/// Walks splash -> login -> main shell.
Future<void> enterApp(WidgetTester tester) async {
  await passSplash(tester);
  // The header can push the button below the fold on a short viewport.
  await tester.ensureVisible(find.widgetWithText(FilledButton, 'Sign in'));
  await tester.pump();
  await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pump(const Duration(milliseconds: 400));
  await dismissAlertInterrupt(tester);
}

/// Timetable moved off the tab bar into More when Cameras took its place.
Future<void> openTimetable(WidgetTester tester) async {
  await tester.tap(
    find.descendant(
      of: find.byType(NavigationBar),
      matching: find.text('Profile'),
    ),
  );
  await tester.pump(const Duration(milliseconds: 400));
  await tester.scrollUntilVisible(
    find.text('Timetable'),
    120,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pump();
  await tester.tap(find.text('Timetable'));
  // The push transition needs to finish before the day chips exist.
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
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

/// Switches account through the People page.
///
/// Signing in now asks for that person's password first, so the dialog has to
/// be completed rather than the row simply tapped.
Future<void> signInAsPerson(WidgetTester tester, String name) async {
  await tester.tap(
    find.descendant(
      of: find.byType(NavigationBar),
      matching: find.text('Profile'),
    ),
  );
  await tester.pump(const Duration(milliseconds: 400));

  await tester.drag(find.byType(ListView).last, const Offset(0, -260));
  await tester.pump(const Duration(milliseconds: 300));
  await tester.tap(find.text('People'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pump(const Duration(milliseconds: 400));

  await tester.scrollUntilVisible(
    find.text(name),
    140,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pump();

  // The Sign in as button on that person's card.
  final card = find.ancestor(of: find.text(name), matching: find.byType(Card));
  await tester.tap(
    find.descendant(of: card, matching: find.text('Sign in as')),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));

  // Complete the password prompt.
  await tester.enterText(find.byType(TextField).last, 'demo');
  await tester.pump();
  await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 600));
}

void main() {
  testWidgets('Diagnostics records every failure branch', (tester) async {
    await enterApp(tester);
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Profile'),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));

    await tester.scrollUntilVisible(
      find.text('Diagnostics'),
      140,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump();
    await tester.tap(find.text('Diagnostics'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 400));

    // A fault record is only worth keeping if it says what the system tried
    // and what it did instead.
    expect(find.text('No reading returned'), findsOneWidget);
    expect(find.textContaining('3 attempts'), findsWidgets);
    expect(find.textContaining('Held the last valid reading'), findsOneWidget);
  });

  testWidgets('Diagnostics can be narrowed to one kind of fault', (
    tester,
  ) async {
    await enterApp(tester);
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Profile'),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));

    await tester.scrollUntilVisible(
      find.text('Diagnostics'),
      140,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump();
    await tester.tap(find.text('Diagnostics'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 400));

    await tester.tap(find.widgetWithText(ChoiceChip, 'Command'));
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Command refused'), findsOneWidget);
    expect(find.text('No reading returned'), findsNothing);
  });

  testWidgets('The score explains itself in one plain sentence', (
    tester,
  ) async {
    await enterApp(tester);
    await tester.scrollUntilVisible(
      find.text('Room comfort score'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump();

    // The card says in words what the score means; the full arithmetic is
    // one tap away under Details rather than crowding the dashboard. The demo
    // opens with smoke present, so the sentence names it.
    expect(find.textContaining('Check: Smoke'), findsOneWidget);
    expect(find.text('Details'), findsOneWidget);
    expect(find.text('Starts at 100'), findsNothing);
  });

  testWidgets('Occupancy reports presence, never an invented head count', (
    tester,
  ) async {
    await enterApp(tester);

    // A PIR cannot count people, so the card reports presence and how long
    // it has held rather than a number the hardware cannot produce.
    await tester.scrollUntilVisible(
      find.textContaining('For the last'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump();
    expect(find.text('Occupied (movement)'), findsWidgets);
    expect(find.textContaining('For the last'), findsOneWidget);
  });

  testWidgets('A critical alert interrupts whatever you were doing', (
    tester,
  ) async {
    // Deliberately does NOT dismiss the dialog: its appearance is the point.
    await passSplash(tester);
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 400));

    // The seeded smoke alert opens on top without being looked for.
    expect(find.text('Smoke detected'), findsWidgets);
    expect(find.widgetWithText(FilledButton, 'Check camera'), findsOneWidget);

    await tester.tap(find.widgetWithText(TextButton, 'Not now'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    // Dismissed once, it does not immediately reappear.
    expect(find.widgetWithText(FilledButton, 'Check camera'), findsNothing);
  });

  testWidgets('A technician cannot manage people', (tester) async {
    await enterApp(tester);
    await signInAsPerson(tester, 'Nurul Aina');

    // Adding people is withheld rather than shown and refused later.
    expect(find.text('Add person'), findsNothing);
    // And so is switching account again, which is an administrator's call.
    expect(find.text('Sign in as'), findsNothing);
  });

  testWidgets('Notifications are addressed to real accounts', (tester) async {
    await enterApp(tester);
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Profile'),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));

    await tester.scrollUntilVisible(
      find.text('Notification Settings'),
      140,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump();
    await tester.tap(find.text('Notification Settings'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 400));

    // The offline grace period exists, so one dropped packet is not an alert.
    await tester.scrollUntilVisible(
      find.text('Offline grace period'),
      160,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump();
    expect(find.text('Offline grace period'), findsOneWidget);

    // Recipients are staff accounts, not a single hardcoded contact.
    await tester.scrollUntilVisible(
      find.text('Dickson Lee'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump();
    expect(find.text('Dickson Lee'), findsWidgets);
  });

  testWidgets('Profile can add a person and sign in as them', (tester) async {
    await enterApp(tester);
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Profile'),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));

    await tester.scrollUntilVisible(
      find.text('People'),
      140,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump();
    await tester.tap(find.text('People'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 400));

    // The seeded staff are all listed.
    expect(find.text('Nurul Aina'), findsWidgets);

    await tester.tap(find.text('Add person'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    await tester.enterText(
      find.widgetWithText(TextFormField, 'e.g. Nurul Aina'),
      'Chan Wei',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'name@university.edu'),
      'wei@university.edu',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Add'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));

    // The new person is appended, so scroll to the bottom of the list.
    await tester.scrollUntilVisible(
      find.text('Chan Wei'),
      160,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump();
    expect(find.text('Chan Wei'), findsWidgets);
  });

  testWidgets('Editing the laboratory renames it across the app', (
    tester,
  ) async {
    await enterApp(tester);
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Profile'),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));

    await tester.scrollUntilVisible(
      find.text('Laboratory Settings'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump();
    await tester.tap(find.text('Laboratory Settings'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 400));

    await tester.enterText(
      find.widgetWithText(TextFormField, 'e.g. Engineering Lab B-03'),
      'Physics Lab A-01',
    );
    await tester.pump();

    // The save button sits below the five fields on a short viewport.
    await tester.drag(find.byType(ListView).last, const Offset(0, -400));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.widgetWithText(FilledButton, 'Save changes'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 400));

    // The dashboard heading reads the edited name, not a constant.
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Dashboard'),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('Physics Lab A-01'), findsWidgets);
  });

  testWidgets('A viewer cannot acknowledge or operate anything', (
    tester,
  ) async {
    await enterApp(tester);
    await signInAsPerson(tester, 'Dr. Lim');

    await tester.pageBack();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));

    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Dashboard'),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));

    // The acknowledge action is withheld rather than shown and broken.
    expect(find.text('Acknowledge'), findsNothing);
  });

  testWidgets('The dashboard says first whether the lab is safe', (
    tester,
  ) async {
    await enterApp(tester);

    // The seeded smoke alert is still unhandled after "Not now", so the
    // verdict at the top must say so in words, not only in colour.
    expect(find.text('Danger'), findsOneWidget);
    expect(find.text('View alerts'), findsOneWidget);
    expect(find.textContaining('need attention'), findsOneWidget);

    // Hardware evidence moved off the main view into Diagnostics.
    expect(find.textContaining('Last packet'), findsNothing);
  });

  testWidgets('Cameras tab shows the installed camera and its state', (
    tester,
  ) async {
    await enterApp(tester);
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Cameras'),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));

    // One board is installed, so there is one view.
    expect(find.text('Front of lab'), findsWidgets);

    // Its state is still shown, because "cannot see" and "nothing is
    // happening" must not look the same.
    expect(find.text('LIVE'), findsWidgets);

    // Which zone the camera can actually see is on its own page, one tap
    // away, so an unwatched corner is still visible as a gap.
    await tester.tap(find.text('Front of lab').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Overall classroom'), findsWidgets);
  });

  testWidgets('The demo never claims to be showing real video', (tester) async {
    await enterApp(tester);
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Cameras'),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));

    // Opening a camera is where the build states what it cannot do.
    await tester.tap(find.text('Front of lab').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('Live view unavailable'), findsWidgets);

    // The explanation of what the build cannot do sits below the diagnostics.
    await tester.drag(find.byType(ListView).last, const Offset(0, -600));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('unavailable in demo'), findsWidgets);
  });

  testWidgets('An alert can be verified against the camera', (tester) async {
    await enterApp(tester);
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Alerts'),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));

    await tester.tap(find.text('Smoke detected').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    await tester.ensureVisible(find.text('View camera'));
    await tester.pump();
    await tester.tap(find.text('View camera'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 400));

    // The page states which alert it is checking, so the view has a purpose.
    expect(find.textContaining('Checking: Smoke detected'), findsOneWidget);
  });

  testWidgets('Splash hands off to the sign-in screen', (tester) async {
    await tester.pumpWidget(SmartLabApp(auth: FakeAuth()));
    expect(find.text('Lab Monitoring System'), findsOneWidget);

    await passSplash(tester);
    expect(find.byType(LoginScreen), findsOneWidget);
  });

  testWidgets('Sign-in rejects an empty password', (tester) async {
    await passSplash(tester);

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Enter your password'),
      '',
    );
    // The header can push the button below the fold on a short viewport.
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pump();

    expect(find.text('Enter your password.'), findsOneWidget);
    expect(find.byType(MainShell), findsNothing);
  });

  testWidgets('Valid credentials open the main shell', (tester) async {
    await enterApp(tester);

    expect(find.byType(MainShell), findsOneWidget);
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.textContaining('Engineering Lab B-03'), findsWidgets);
  });

  testWidgets('Bottom navigation reaches every destination', (tester) async {
    await enterApp(tester);

    for (final tab in ['Cameras', 'Control', 'Alerts', 'Profile']) {
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text(tab),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(
        find.widgetWithText(PageHeading, tab),
        findsOneWidget,
        reason: 'Expected the $tab page to be visible',
      );
    }
  });

  testWidgets('Alert filters narrow the visible list', (tester) async {
    await enterApp(tester);
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Alerts'),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Smoke detected'), findsOneWidget);

    // Filters follow what a person has to do: an open alert is under
    // "Needs action" and not under "Handled".
    await tester.tap(find.widgetWithText(FilterChip, 'Needs action'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Smoke detected'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilterChip, 'Handled'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Smoke detected'), findsNothing);
  });

  testWidgets('Acknowledging an alert updates its status', (tester) async {
    await enterApp(tester);
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Alerts'),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));

    final before = find.widgetWithText(FilledButton, 'Acknowledge');
    final openCount = before.evaluate().length;
    expect(openCount, greaterThan(0));
    await tester.tap(before.first);
    await tester.pump(const Duration(milliseconds: 400));

    // The card now names who is handling it, and has no button left.
    expect(find.textContaining('Handled by'), findsWidgets);
    expect(
      find.widgetWithText(FilledButton, 'Acknowledge'),
      findsNWidgets(openCount - 1),
    );
  });

  testWidgets('Manual control unlocks only when automatic is off', (
    tester,
  ) async {
    await enterApp(tester);
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Control'),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));

    // Device switches are disabled while automatic control owns the room.
    final deviceSwitch = tester.widget<Switch>(find.byType(Switch).at(1));
    expect(deviceSwitch.onChanged, isNull);

    await tester.tap(find.byType(Switch).first);
    await tester.pump(const Duration(milliseconds: 400));

    final unlocked = tester.widget<Switch>(find.byType(Switch).at(1));
    expect(unlocked.onChanged, isNotNull);
  });

  testWidgets('Timetable day selection swaps the listed classes', (
    tester,
  ) async {
    await enterApp(tester);
    await openTimetable(tester);

    expect(find.text('Software Engineering'), findsOneWidget);

    await tester.tap(find.widgetWithText(ChoiceChip, 'Tue'));
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Software Engineering'), findsNothing);
    expect(find.text('Embedded Systems'), findsOneWidget);
  });

  testWidgets('Sign out returns to the sign-in screen', (tester) async {
    await enterApp(tester);
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Profile'),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));

    // The sign-out tile sits below the fold on a phone.
    await tester.scrollUntilVisible(
      find.text('Sign out'),
      140,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Sign out'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.widgetWithText(FilledButton, 'Sign out'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 600));

    expect(find.byType(LoginScreen), findsOneWidget);
  });

  testWidgets('Timetable includes Saturday and Sunday', (tester) async {
    await enterApp(tester);
    await openTimetable(tester);

    expect(find.widgetWithText(ChoiceChip, 'Sat'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'Sun'), findsOneWidget);

    await tester.tap(find.widgetWithText(ChoiceChip, 'Sat'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Robotics Club (Open Lab)'), findsOneWidget);
  });

  testWidgets('Acknowledging records who is handling the alert', (
    tester,
  ) async {
    await enterApp(tester);
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Alerts'),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.textContaining('Handled by Dickson Lee'), findsNothing);

    await tester.tap(find.widgetWithText(FilledButton, 'Acknowledge').first);
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.textContaining('Handled by Dickson Lee'), findsWidgets);
  });

  testWidgets('The dashboard switches between light and dark', (tester) async {
    await enterApp(tester);
    Brightness brightness() =>
        Theme.of(tester.element(find.byType(DashboardScreen))).brightness;

    expect(brightness(), Brightness.light);

    await tester.tap(find.byTooltip('Switch to dark mode'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(brightness(), Brightness.dark);

    await tester.tap(find.byTooltip('Switch to light mode'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(brightness(), Brightness.light);
  });

  testWidgets('History is reachable from the dashboard', (tester) async {
    await enterApp(tester);

    await tester.tap(find.byTooltip('History and logs'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));

    expect(find.widgetWithText(AppBar, 'History and Logs'), findsOneWidget);
  });

  testWidgets('About has been removed from More', (tester) async {
    await enterApp(tester);
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Profile'),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('About'), findsNothing);
  });

  testWidgets('Ventilation fan is not part of the system', (tester) async {
    await enterApp(tester);
    expect(find.textContaining('Ventilation'), findsNothing);

    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Control'),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('Ventilation'), findsNothing);
    expect(find.textContaining('Lighting'), findsWidgets);
  });
}
