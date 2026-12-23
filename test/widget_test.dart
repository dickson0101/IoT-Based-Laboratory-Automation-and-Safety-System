// Behaviour tests for the Laboratory System app, without Firebase.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:lab_monitoring_system/main.dart';
import 'package:lab_monitoring_system/screens/automation_settings_screen.dart';
import 'package:lab_monitoring_system/logic/alarm_advice.dart';
import 'package:lab_monitoring_system/models/lab_models.dart';
import 'package:lab_monitoring_system/models/lab_records.dart';
import 'package:lab_monitoring_system/models/lab_status.dart';
import 'package:lab_monitoring_system/screens/login_screen.dart';
import 'package:lab_monitoring_system/screens/main_shell.dart';
import 'package:lab_monitoring_system/state/lab_state.dart';

import 'fake_auth.dart';
import 'support/example_lab.dart';

Future<void> settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pump(const Duration(milliseconds: 500));
}

Future<void> open(WidgetTester tester, LabState lab) async {
  tester.view.physicalSize = const Size(412, 1100);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    LaboratoryApp(auth: FakeAuth(savedSession: true), state: lab),
  );
  await tester.pump(const Duration(milliseconds: 2000));
  await settle(tester);
}

Future<void> tapText(WidgetTester tester, String text) async {
  await tester.ensureVisible(find.text(text).last);
  await tester.pump();
  await tester.tap(find.text(text).last);
  await settle(tester);
}

/// An alarm, High unless [gas] says otherwise, seen by a technician unless
/// [role] says otherwise.
LabState alarm({
  UserRole role = UserRole.technician,
  SafetyLevel level = SafetyLevel.confirmed,
  GasLevel? gas,
  bool canCheck = true,
  bool canRaise = false,
  bool acknowledged = false,
  FakeBackend? backend,
}) => exampleLab(
  role: role,
  backend: backend,
  status: exampleStatus(
    level: level,
    gas: gas,
    canCheck: canCheck,
    canRaise: canRaise,
    eventId: 'evt-2',
  ),
)..applyAlerts([exampleAlert(acknowledged: acknowledged)]);

void main() {
  group('Sign-in', () {
    testWidgets('no saved sign-in lands on the sign-in page', (tester) async {
      await tester.pumpWidget(
        LaboratoryApp(auth: FakeAuth(), state: LabState()),
      );
      await tester.pump(const Duration(milliseconds: 2000));
      await settle(tester);
      expect(find.byType(LoginScreen), findsOneWidget);
    });

    testWidgets('signing in opens the app', (tester) async {
      await tester.pumpWidget(
        LaboratoryApp(auth: FakeAuth(), state: exampleLab()),
      );
      await tester.pump(const Duration(milliseconds: 2000));
      await settle(tester);
      await fillSignInForm(tester);
      await tester.ensureVisible(find.widgetWithText(FilledButton, 'Sign in'));
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
      await settle(tester);
      expect(find.byType(MainShell), findsOneWidget);
    });

    testWidgets('signing out returns to sign-in', (tester) async {
      await open(tester, exampleLab(role: UserRole.student));
      tester.view.physicalSize = const Size(412, 2600);
      await tapText(tester, 'Settings');
      await tapText(tester, 'Sign out');
      await tapText(tester, 'Sign out');
      expect(find.byType(LoginScreen), findsOneWidget);
    });

    testWidgets('no data is shown before the profile loads', (tester) async {
      await open(tester, LabState(clock: () => exampleNow));
      expect(find.text('Loading your account'), findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing);
      expect(find.textContaining('°'), findsNothing);
    });

    testWidgets('an account without a profile gets nothing', (tester) async {
      await open(tester, LabState()..applyAccount(AccountState.noProfile));
      expect(find.text('This account has no access'), findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing);
    });

    testWidgets('an unknown role is named as a problem', (tester) async {
      await open(tester, LabState()..applyAccount(AccountState.unknownRole));
      expect(find.text("This account's role is not valid"), findsOneWidget);
      expect(find.text('Lecturer'), findsNothing);
    });
  });

  group('Home', () {
    testWidgets('normal says safe; the plan is on Schedule, not Home', (
      tester,
    ) async {
      await open(tester, exampleLab());
      expect(find.byType(NavigationDestination), findsNWidgets(5));
      expect(find.textContaining(RegExp(r'\bSafe\b')), findsOneWidget);
      expect(find.text('28.4°C'), findsOneWidget);
      expect(find.text('Embedded Systems'), findsNothing);
      expect(find.text('FYP testing'), findsNothing);
      // Every device is a tile with its state; the radar shows who is in.
      // No light sensor or PIR since 2026-12-04.
      expect(find.text('ON'), findsNWidgets(4));
      expect(find.text('Someone'), findsOneWidget);
      expect(find.text('Light'), findsNothing);
      expect(find.text('PIR · movement'), findsNothing);
    });

    testWidgets('offline shows the date and claims nothing', (tester) async {
      await open(
        tester,
        exampleLab(
          status: exampleStatus(
            at: exampleNow.subtract(const Duration(days: 3)),
          ),
        ),
      );
      expect(find.textContaining('Board offline since 20 Nov'), findsOneWidget);
      expect(find.textContaining(RegExp(r'\bSafe\b')), findsNothing);
      expect(find.text('Unknown'), findsNWidgets(4));
      expect(find.textContaining('in use'), findsNothing);
      expect(find.text('In use'), findsNothing);
      expect(find.text('Someone'), findsNothing);
    });

    testWidgets('an empty cloud invents no readings', (tester) async {
      final lab = LabState(clock: () => exampleNow)
        ..applyAccount(AccountState.ready, person(UserRole.student))
        ..applyNoStatus();
      await open(tester, lab);
      expect(find.text('--'), findsWidgets);
      expect(find.textContaining('°C'), findsNothing);
      expect(find.text('No data from the board'), findsOneWidget);
      expect(find.textContaining(RegExp(r'\bSafe\b')), findsNothing);
    });

    testWidgets('Alerts says all clear, or lists each thing', (tester) async {
      await open(tester, exampleLab());
      await tapText(tester, 'Alerts');
      expect(find.text('Nothing needs attention'), findsOneWidget);
    });

    testWidgets('Alerts lists a silent sensor and an alarm', (tester) async {
      final lab = exampleLab(
        status: exampleStatus(temperature: null, level: SafetyLevel.suspected),
      );
      await open(tester, lab);
      await tapText(tester, 'Alerts');
      expect(find.text('Temperature sensor not answering'), findsOneWidget);
      expect(find.text('Gas: Low'), findsOneWidget);
      expect(find.text('Nothing needs attention'), findsNothing);
    });

    testWidgets('Alerts shows five past alarms, then Show all', (tester) async {
      final lab = exampleLab()
        ..applyAlerts([
          for (var i = 0; i < 8; i++)
            exampleAlert(
              id: 'evt-$i',
              stage: AlertStage.legacy,
              at: exampleNow.subtract(Duration(days: i + 1)),
            ),
        ]);
      await open(tester, lab);
      await tapText(tester, 'Alerts');
      expect(find.text('Gas detected'), findsNWidgets(5));
      await tapText(tester, 'Show all 8');
      expect(find.text('All alerts · 8'), findsOneWidget);
      expect(find.text('Gas detected', skipOffstage: false), findsWidgets);
    });

    testWidgets('a possible smoke event is one yellow card', (tester) async {
      await open(
        tester,
        exampleLab(status: exampleStatus(level: SafetyLevel.suspected)),
      );
      expect(find.text('Gas: Low'), findsOneWidget);
      expect(find.text('Gas: High'), findsNothing);
    });

    testWidgets('demo mode stays off Home, as the presenter asked', (
      tester,
    ) async {
      await open(
        tester,
        exampleLab(
          status: exampleStatus(
            demo: const DemoStatus(active: true, minute: 465),
          ),
        ),
      );
      expect(find.textContaining('DEMO MODE'), findsNothing);
    });

    testWidgets('light and dark switch', (tester) async {
      final lab = exampleLab();
      await open(tester, lab);
      await tester.tap(find.byTooltip('Switch to dark mode'));
      await settle(tester);
      expect(lab.isDarkMode, isTrue);
    });
  });

  group('Danger', () {
    testWidgets('it replaces Home and says it once', (tester) async {
      await open(tester, alarm());
      expect(find.text('Gas: High'), findsOneWidget);
      // Simpler flow (2026-12-21): no separate "I'll handle it" step.
      expect(find.text("I'll handle it"), findsNothing);
      expect(find.text('Lights and cooling'), findsNothing);
      expect(find.text('28.4°'), findsNothing);
      expect(find.textContaining('OFFLINE'), findsNothing);
    });

    testWidgets('a new alarm interrupts whatever page is open', (tester) async {
      final lab = exampleLab();
      await open(tester, lab);
      await tapText(tester, 'Lights and cooling');
      lab.applyStatus(
        exampleStatus(level: SafetyLevel.confirmed, eventId: 'evt-3'),
      );
      await settle(tester);
      expect(find.text('Gas: High'), findsOneWidget);
    });

    testWidgets('a second event interrupts again', (tester) async {
      final lab = alarm();
      await open(tester, lab);
      await tapText(tester, 'Schedule');
      expect(find.text('Gas: High'), findsNothing);
      lab.applyStatus(exampleStatus());
      lab.applyStatus(
        exampleStatus(level: SafetyLevel.confirmed, eventId: 'evt-4'),
      );
      await settle(tester);
      expect(find.text('Gas: High'), findsOneWidget);
    });

    // Supervisor's review, 2026-12-19: no waiting for the gas to fall.
    testWidgets('a technician may close while the gas is still high', (
      tester,
    ) async {
      await open(tester, alarm(acknowledged: true));
      final button = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Close alarm'),
      );
      expect(button.onPressed, isNotNull);
    });

    testWidgets('closing asks one question, then sends it', (tester) async {
      final backend = FakeBackend();
      await open(tester, alarm(acknowledged: true, backend: backend));
      await tapText(tester, 'Close alarm');
      for (final outcome in CheckOutcome.values) {
        expect(find.text(outcome.label), findsOneWidget);
      }
      expect(find.text('How did you check?'), findsNothing);
      // Nothing is sent until an answer is picked.
      final waiting = find.widgetWithText(FilledButton, 'Choose an answer');
      expect(tester.widget<FilledButton>(waiting).onPressed, isNull);
      expect(backend.writes, isEmpty);
      await tapText(tester, 'No problem found');
      await tester.tap(find.widgetWithText(FilledButton, 'Close alarm').last);
      await settle(tester);
      final (what, value) = backend.writes.single;
      expect(what, 'command:roomCheck');
      final fields = value! as Map<String, Object?>;
      expect(fields['outcome'], 'false');
      expect(fields.containsKey('how'), isFalse);
    });

    testWidgets('Medium is amber and says who has been told', (tester) async {
      await open(tester, alarm(gas: GasLevel.medium, canRaise: true));
      expect(find.text('Gas: Medium'), findsOneWidget);
      expect(find.textContaining('Technicians have been told'), findsOneWidget);
    });

    testWidgets('a technician raises a Medium alarm to High', (tester) async {
      final backend = FakeBackend();
      await open(
        tester,
        alarm(
          gas: GasLevel.medium,
          canRaise: true,
          acknowledged: true,
          backend: backend,
        ),
      );
      await tapText(tester, 'Raise to High');
      // One confirmation, nothing else to answer.
      expect(find.text('Raise to High?'), findsOneWidget);
      expect(backend.writes, isEmpty);
      await tester.tap(find.widgetWithText(FilledButton, 'Raise to High').last);
      await settle(tester);
      final (what, value) = backend.writes.single;
      expect(what, 'command:raiseHigh');
      expect((value! as Map<String, Object?>).containsKey('how'), isFalse);
    });

    testWidgets('High: nothing left to raise', (tester) async {
      await open(tester, alarm());
      expect(find.text('Raise to High'), findsNothing);
      expect(find.textContaining('Everybody has been told'), findsOneWidget);
    });

    for (final level in [SafetyLevel.confirmed, SafetyLevel.clear]) {
      testWidgets('staff can switch lights while ${level.name}', (
        tester,
      ) async {
        final backend = FakeBackend();
        await open(
          tester,
          alarm(role: UserRole.administrator, level: level, backend: backend),
        );
        await tapText(tester, 'Switch lights');
        expect(find.textContaining('cooling stays off'), findsOneWidget);
        await tester.tap(find.byType(Switch).first);
        await settle(tester);
        final (what, value) = backend.writes.single;
        expect(what, 'command:slot1');
        expect((value! as Map<String, Object?>)['on'], false);
      });
    }

    testWidgets('cooling cannot be switched during a High alarm', (
      tester,
    ) async {
      await open(tester, alarm(role: UserRole.administrator));
      await tapText(tester, 'Switch lights');
      expect(tester.widget<Switch>(find.byType(Switch).last).onChanged, isNull);
    });

    for (final role in [UserRole.administrator, UserRole.viewer]) {
      testWidgets('${role.label}: a technician answers, not them', (
        tester,
      ) async {
        await open(
          tester,
          alarm(role: role, gas: GasLevel.medium, canRaise: true),
        );
        expect(find.textContaining('A technician will check'), findsOneWidget);
        expect(find.text("I'll handle it"), findsNothing);
        expect(find.text('Close alarm'), findsNothing);
        expect(find.text('Raise to High'), findsNothing);
      });
    }

    testWidgets('a student is told to stay out', (tester) async {
      await open(tester, alarm(role: UserRole.student));
      expect(find.textContaining('Stay out of the lab'), findsOneWidget);
      expect(find.text("I'll handle it"), findsNothing);
      expect(find.text('Close alarm'), findsNothing);
      expect(find.text('Switch lights'), findsNothing);
    });
  });

  group('Devices', () {
    testWidgets('a switch only asks, and waits', (tester) async {
      final backend = FakeBackend();
      await open(tester, exampleLab(backend: backend));
      await tapText(tester, 'Lights and cooling');
      await tester.tap(find.byType(Switch).first);
      await settle(tester);
      expect(backend.writes.single.$1, 'command:slot1');
      expect(find.text('Waiting for the board'), findsOneWidget);
      expect(tester.widget<Switch>(find.byType(Switch).first).value, isTrue);
    });

    testWidgets('manual offers the way back', (tester) async {
      final backend = FakeBackend();
      await open(
        tester,
        exampleLab(backend: backend, status: exampleStatus(manual: true)),
      );
      await tapText(tester, 'Lights and cooling');
      expect(find.textContaining('empty for 15 minutes'), findsOneWidget);
      await tapText(tester, 'All back to automatic');
      expect(backend.writes.single.$1, 'command:allAuto');
    });

    testWidgets('automatic says lights wait for someone', (tester) async {
      await open(tester, exampleLab());
      await tapText(tester, 'Lights and cooling');
      expect(find.textContaining('when someone is in'), findsOneWidget);
    });

    testWidgets('a student sees states without switches', (tester) async {
      await open(tester, exampleLab(role: UserRole.student));
      await tapText(tester, 'Lights and cooling');
      expect(find.byType(Switch), findsNothing);
      expect(find.text('Front'), findsOneWidget);
    });
  });

  group('Schedule', () {
    testWidgets('three days show at once; the rest are a swipe away', (
      tester,
    ) async {
      await open(tester, exampleLab());
      await tapText(tester, 'Schedule');
      for (final day in ['Mon', 'Tue', 'Wed']) {
        expect(find.text(day).hitTestable(), findsOneWidget);
      }
      expect(find.text('Sun'), findsOneWidget);
      expect(find.text('Sun').hitTestable(), findsNothing);
    });

    testWidgets('nothing promises lights before anyone is in', (tester) async {
      await open(tester, exampleLab());
      tester.view.physicalSize = const Size(412, 2600);
      await tapText(tester, 'Schedule');
      expect(find.textContaining('Lights come on 15'), findsNothing);
      expect(find.textContaining('Cooling starts 15 min before'), findsWidgets);
    });

    testWidgets('an empty timetable gives one hint and one add button', (
      tester,
    ) async {
      final lab = exampleLab()
        ..applySchedule(const {})
        ..applyBookings(const [])
        ..applySettings(const LabSettings(openFromMinute: 0, openToMinute: 30));
      await open(tester, lab);
      await tapText(tester, 'Schedule');
      expect(find.textContaining('Nothing on Monday'), findsOneWidget);
      expect(find.byTooltip('Add class'), findsOneWidget);
    });

    testWidgets('a student books a free time', (tester) async {
      final backend = FakeBackend();
      final lab = exampleLab(role: UserRole.student, backend: backend);
      await open(tester, lab);
      tester.view.physicalSize = const Size(412, 2600);
      await tapText(tester, 'Schedule');
      expect(find.byTooltip('Add class'), findsNothing);
      expect(find.byTooltip('Edit'), findsNothing);
      // Only on their own booking.
      expect(find.byTooltip('Cancel booking'), findsOneWidget);
      // One booking at a time: theirs is over or cancelled first.
      lab.applyBookings(const []);
      await tester.pump();
      // Under the week grid.
      await tester.scrollUntilVisible(
        find.widgetWithText(FilledButton, 'Book').last,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      // Mid-screen, clear of the tab bar.
      await Scrollable.ensureVisible(
        tester.element(find.widgetWithText(FilledButton, 'Book').last),
        alignment: 0.5,
      );
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Book').last);
      await settle(tester);
      await tester.enterText(find.byType(TextField).last, 'Study');
      await tester.tap(find.widgetWithText(FilledButton, 'Book').last);
      await settle(tester);
      expect(backend.writes.single.$1, 'book');
    });

    testWidgets('an administrator adds a class', (tester) async {
      final backend = FakeBackend();
      await open(
        tester,
        exampleLab(role: UserRole.administrator, backend: backend),
      );
      await tapText(tester, 'Schedule');
      await tester.tap(find.byTooltip('Add class'));
      await settle(tester);
      await tester.enterText(
        find.widgetWithText(TextField, 'Subject'),
        'Robotics',
      );
      await tapText(tester, 'Add class');
      expect(backend.storedWeek[0]!.single.subject, 'Robotics');
    });
  });

  group('Settings', () {
    testWidgets('the laboratory is one line: name and where it is', (
      tester,
    ) async {
      final backend = FakeBackend();
      await open(tester, exampleLab(backend: backend));
      await tapText(tester, 'Settings');
      await tapText(tester, 'Laboratory');
      expect(find.text('Building and level'), findsNothing);
      expect(find.text('Room number'), findsNothing);
      // The old three parts join once; B-03 is already in the name.
      expect(
        find.text('Engineering Lab B-03, Block B, Level 3'),
        findsOneWidget,
      );
      await tester.enterText(
        find.text('Engineering Lab B-03, Block B, Level 3'),
        'Lab 1, Level 3, LEB 332',
      );
      // A tall screen, so the whole page (Save at the bottom) is built.
      tester.view.physicalSize = const Size(412, 2600);
      await tester.pumpAndSettle();
      await tapText(tester, 'Save changes');
      final saved = backend.writes.last.$2! as LabSettings;
      expect(
        (saved.name, saved.building, saved.roomNumber),
        ('Lab 1, Level 3, LEB 332', '', ''),
      );
    });

    testWidgets('an administrator moves the alarm levels', (tester) async {
      final backend = FakeBackend();
      await open(tester, exampleLab(backend: backend));
      await tapText(tester, 'Settings');
      await tapText(tester, 'Thresholds');
      // One gas number to move; the other two follow it (2026-12-22).
      expect(find.text('Gas above'), findsOneWidget);
      for (final mv in ['700 mV', '900 mV', '1200 mV']) {
        expect(find.text(mv), findsOneWidget);
      }
      expect(find.text('45 °C'), findsOneWidget);
      // No button to press: the AI looks by itself. Without a day of
      // readings it says so instead of guessing.
      expect(find.text('Suggest with AI'), findsNothing);
      expect(
        find.textContaining('A suggestion needs 30 minutes of readings'),
        findsOneWidget,
      );
      await tester.tap(find.byTooltip('What these mean'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Medium tells the technicians'),
        findsOneWidget,
      );
      Navigator.of(tester.element(find.text('What these mean').last)).pop();
      await tester.pumpAndSettle();
      // The sliders stop at the limits the board keeps to.
      final smoke = tester.widget<Slider>(find.byType(Slider).at(2));
      expect((smoke.min, smoke.max), (900, 4000));
      final heat = tester.widget<Slider>(find.byType(Slider).at(3));
      expect((heat.min, heat.max), (35, 50));
      await tapText(tester, 'Save changes');
      final saved = backend.writes.last.$2! as LabSettings;
      expect((saved.smokeAlarmMv, saved.heatAlarmC), (1200, 45));
      expect(saved.gasRiseMv, 250); // kept as it was
    });

    testWidgets('the AI suggestion is said once, one tap to use', (
      tester,
    ) async {
      AutomationSettingsScreen.showAdvice(
        const AlarmAdvice(
          riseMv: 300,
          levelMv: 1300,
          heatC: 42,
          why: [],
          byAi: true,
        ),
      );
      addTearDown(() => AutomationSettingsScreen.showAdvice(null));
      final backend = FakeBackend();
      await open(tester, exampleLab(backend: backend));
      await tapText(tester, 'Settings');
      await tapText(tester, 'Thresholds');
      // One number per level: no "normal · alarm at" line to disagree with
      // the reading or the suggestion (supervisor's review, 2026-12-19).
      expect(find.textContaining('· alarm at'), findsNothing);
      // Only what would change, not all three numbers again.
      expect(find.text('AI suggests'), findsOneWidget);
      expect(find.text('Low above 800 mV'), findsOneWidget);
      expect(find.text('Too hot at 42 °C'), findsOneWidget);
      await tapText(tester, 'Use');
      expect(find.text('AI suggests'), findsNothing);
      expect(find.text('Same as the AI suggestion'), findsOneWidget);
      for (final mv in ['800 mV', '1000 mV', '1300 mV']) {
        expect(find.text(mv), findsOneWidget);
      }
      await tapText(tester, 'Save changes');
      final saved = backend.writes.last.$2! as LabSettings;
      expect((saved.smokeAlarmMv, saved.heatAlarmC), (1300, 42));
    });

    testWidgets('alarm levels fit a narrow phone with large text', (
      tester,
    ) async {
      AutomationSettingsScreen.showAdvice(
        const AlarmAdvice(
          riseMv: 300,
          levelMv: 1300,
          heatC: 42,
          why: [],
          byAi: true,
        ),
      );
      addTearDown(() => AutomationSettingsScreen.showAdvice(null));
      await open(tester, exampleLab());
      await tapText(tester, 'Settings');
      await tapText(tester, 'Thresholds');
      // An overflow fails the test by itself.
      tester.view.physicalSize = const Size(320, 2600);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpAndSettle();
      expect(find.text('Low above 800 mV'), findsOneWidget);
    });

    final pages = {
      UserRole.administrator: [
        'Report and readings', 'Equipment health', 'Laboratory', 'People', //
        'Devices', 'Thresholds', 'Notifications', 'Demo mode', //
        'Booking requests',
      ],
      // Their own phone's notifications only.
      UserRole.viewer: ['Notifications'],
      UserRole.student: ['Notifications'],
    };
    for (final MapEntry(key: role, value: allowed) in pages.entries) {
      testWidgets('${role.label} sees only what it can use', (tester) async {
        await open(tester, exampleLab(role: role));
        await tapText(tester, 'Settings');
        for (final page in pages[UserRole.administrator]!) {
          expect(
            find.text(page, skipOffstage: true),
            // "Laboratory" is also a group's title.
            !allowed.contains(page)
                ? findsNothing
                : page == 'Laboratory'
                ? findsNWidgets(2)
                : findsOneWidget,
            reason: page,
          );
        }
        expect(find.text('Diagnostics'), findsNothing);
        expect(find.text('Electricity report'), findsNothing);
      });
    }

    testWidgets('notifications list people to tick, and never say Delivered', (
      tester,
    ) async {
      await open(tester, exampleLab());
      await tapText(tester, 'Settings');
      await tapText(tester, 'Notifications');
      expect(find.text('Email'), findsOneWidget);
      expect(find.text('WhatsApp'), findsOneWidget);
      expect(find.textContaining('Delivered'), findsNothing);
    });
  });

  testWidgets('anyone can report a problem', (tester) async {
    final backend = FakeBackend();
    await open(tester, exampleLab(role: UserRole.viewer, backend: backend));
    await tapText(tester, 'Report a problem');
    await tester.enterText(find.byType(TextFormField).at(0), 'Rear bench');
    await tester.enterText(find.byType(TextFormField).at(1), 'Loose socket');
    await tapText(tester, 'Send report');
    expect(backend.writes.single, ('problem', 'Loose socket'));
  });

  // The user's request, 2026-12-21: a technician fixes problems, so Home
  // and Settings lead to Equipment health, not to Report a problem.
  testWidgets('a technician goes straight to Equipment health', (tester) async {
    await open(tester, exampleLab(role: UserRole.technician));
    expect(find.text('Report a problem'), findsNothing);
    await tapText(tester, 'Equipment health');
    expect(find.byTooltip('Add a problem'), findsOneWidget);
  });

  testWidgets("a technician's Settings has Equipment health", (tester) async {
    await open(tester, exampleLab(role: UserRole.technician));
    await tapText(tester, 'Settings');
    expect(find.text('Equipment health'), findsOneWidget);
    expect(find.text('Report a problem'), findsNothing);
  });

  // 2026-12-21: wrong records can be removed, by an administrator only.
  group('Deleting an equipment health record', () {
    final record = HealthItem(
      id: 'sys-mq2-high',
      fromBoard: true,
      location: 'MQ-2',
      note: 'The gas sensor has read high for 30 minutes with no alarm.',
      open: true,
      createdAt: exampleNow,
    );

    testWidgets('the administrator confirms, then it is deleted', (
      tester,
    ) async {
      final backend = FakeBackend();
      final lab = exampleLab(backend: backend)..applyHealth([record]);
      await open(tester, lab);
      await tapText(tester, 'Settings');
      await tapText(tester, 'Equipment health');
      await tapText(tester, 'Delete');
      expect(find.text('Delete this record?'), findsOneWidget);
      expect(backend.writes, isEmpty);
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await settle(tester);
      expect(backend.writes.single, ('deleteProblem', 'sys-mq2-high'));
    });

    testWidgets('a technician marks it fixed but cannot delete', (
      tester,
    ) async {
      final lab = exampleLab(role: UserRole.technician)..applyHealth([record]);
      await open(tester, lab);
      await tapText(tester, 'Equipment health · 1 open');
      expect(find.text('Mark fixed'), findsOneWidget);
      expect(find.text('Delete'), findsNothing);
    });
  });
}
