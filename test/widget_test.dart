// Behaviour tests for the Smart Lab app, without Firebase.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:lab_monitoring_system/main.dart';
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
    SmartLabApp(auth: FakeAuth(savedSession: true), state: lab),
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

LabState alarm({
  UserRole role = UserRole.technician,
  SafetyLevel level = SafetyLevel.confirmed,
  bool canCheck = false,
  bool acknowledged = false,
  FakeBackend? backend,
}) => exampleLab(
  role: role,
  backend: backend,
  status: exampleStatus(level: level, canCheck: canCheck, eventId: 'evt-2'),
)..applyAlerts([exampleAlert(acknowledged: acknowledged)]);

void main() {
  group('Sign-in', () {
    testWidgets('no saved sign-in lands on the sign-in page', (tester) async {
      await tester.pumpWidget(SmartLabApp(auth: FakeAuth(), state: LabState()));
      await tester.pump(const Duration(milliseconds: 2000));
      await settle(tester);
      expect(find.byType(LoginScreen), findsOneWidget);
    });

    testWidgets('signing in opens the app', (tester) async {
      await tester.pumpWidget(
        SmartLabApp(auth: FakeAuth(), state: exampleLab()),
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
    testWidgets('normal says safe, with now and next', (tester) async {
      await open(tester, exampleLab());
      expect(find.byType(NavigationDestination), findsNWidgets(5));
      expect(find.textContaining(RegExp(r'\bSafe\b')), findsOneWidget);
      expect(find.text('28.4°C'), findsOneWidget);
      expect(find.text('Embedded Systems'), findsWidgets);
      expect(find.text('FYP testing'), findsWidgets);
      // Every device is a tile with its state; the radar and the PIR are
      // shown apart, so each can be seen working.
      expect(find.text('ON'), findsNWidgets(4));
      expect(find.text('Someone'), findsOneWidget);
      expect(find.text('Quiet'), findsOneWidget);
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
      expect(find.text('Possible smoke'), findsOneWidget);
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
      expect(find.text('Smoke detected'), findsNWidgets(5));
      await tapText(tester, 'Show all 8');
      expect(find.text('All alerts · 8'), findsOneWidget);
      expect(find.text('Smoke detected', skipOffstage: false), findsWidgets);
    });

    testWidgets('a possible smoke event is one yellow card', (tester) async {
      await open(
        tester,
        exampleLab(status: exampleStatus(level: SafetyLevel.suspected)),
      );
      expect(find.text('Possible smoke'), findsOneWidget);
      expect(find.text('Smoke detected'), findsNothing);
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
      expect(find.text('Smoke detected'), findsOneWidget);
      expect(find.text("I'll handle it"), findsOneWidget);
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
      expect(find.text('Smoke detected'), findsOneWidget);
    });

    testWidgets('a second event interrupts again', (tester) async {
      final lab = alarm();
      await open(tester, lab);
      await tapText(tester, 'Schedule');
      expect(find.text('Smoke detected'), findsNothing);
      lab.applyStatus(exampleStatus());
      lab.applyStatus(
        exampleStatus(level: SafetyLevel.confirmed, eventId: 'evt-4'),
      );
      await settle(tester);
      expect(find.text('Smoke detected'), findsOneWidget);
    });

    testWidgets('handling it writes one acknowledgement', (tester) async {
      final backend = FakeBackend();
      await open(tester, alarm(backend: backend));
      await tapText(tester, "I'll handle it");
      expect(backend.writes.single.$1, 'acknowledge');
    });

    testWidgets('room check waits for normal readings', (tester) async {
      await open(tester, alarm(acknowledged: true));
      final button = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Room checked'),
      );
      expect(button.onPressed, isNull);
    });

    testWidgets('room check asks why, then sends it', (tester) async {
      final backend = FakeBackend();
      await open(
        tester,
        alarm(
          level: SafetyLevel.clear,
          canCheck: true,
          acknowledged: true,
          backend: backend,
        ),
      );
      await tapText(tester, 'Room checked');
      expect(backend.writes, isEmpty);
      for (final outcome in CheckOutcome.values) {
        expect(find.text(outcome.label), findsOneWidget);
      }
      await tapText(tester, 'False alarm');
      expect(backend.writes.single.$1, 'command:roomCheck');
    });

    for (final level in [SafetyLevel.confirmed, SafetyLevel.clear]) {
      testWidgets('staff can switch lights while ${level.name}', (
        tester,
      ) async {
        final backend = FakeBackend();
        await open(
          tester,
          alarm(
            level: level,
            canCheck: level == SafetyLevel.clear,
            backend: backend,
          ),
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

    testWidgets('cooling cannot be switched during an alarm', (tester) async {
      await open(tester, alarm());
      await tapText(tester, 'Switch lights');
      expect(tester.widget<Switch>(find.byType(Switch).last).onChanged, isNull);
    });

    testWidgets('a student is told to stay out', (tester) async {
      await open(tester, alarm(role: UserRole.student));
      expect(find.textContaining('Stay out of the lab'), findsOneWidget);
      expect(find.text("I'll handle it"), findsNothing);
      expect(find.text('Room checked'), findsNothing);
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
      await open(tester, exampleLab(role: UserRole.student, backend: backend));
      tester.view.physicalSize = const Size(412, 2600);
      await tapText(tester, 'Schedule');
      expect(find.byTooltip('Add class'), findsNothing);
      expect(find.byTooltip('Edit'), findsNothing);
      // Only on their own booking.
      expect(find.byTooltip('Cancel booking'), findsOneWidget);
      expect(find.byTooltip('Give to a lecturer'), findsNothing);
      // Under the week grid.
      await tester.scrollUntilVisible(
        find.widgetWithText(TextButton, 'Book').first,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      // Mid-screen, clear of the tab bar.
      await Scrollable.ensureVisible(
        tester.element(find.widgetWithText(TextButton, 'Book').first),
        alignment: 0.5,
      );
      await tester.pump();
      await tester.tap(find.widgetWithText(TextButton, 'Book').first);
      await settle(tester);
      await tester.enterText(find.byType(TextField).last, 'Study');
      await tester.tap(find.widgetWithText(FilledButton, 'Book').last);
      await settle(tester);
      expect(backend.writes.single.$1, 'book');
    });

    testWidgets('a technician adds a class', (tester) async {
      final backend = FakeBackend();
      await open(
        tester,
        exampleLab(role: UserRole.technician, backend: backend),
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
    testWidgets('an administrator moves the alarm levels', (tester) async {
      final backend = FakeBackend();
      await open(tester, exampleLab(backend: backend));
      await tapText(tester, 'Settings');
      await tapText(tester, 'Thresholds');
      expect(find.text('Smoke alarm above: 1200 mV'), findsOneWidget);
      expect(find.text('Too hot at: 45 °C'), findsOneWidget);
      expect(find.textContaining('fixed in the board'), findsNothing);
      // The sliders stop at the limits the board keeps to.
      final smoke = tester.widget<Slider>(find.byType(Slider).at(2));
      expect((smoke.min, smoke.max), (900, 2000));
      final heat = tester.widget<Slider>(find.byType(Slider).at(3));
      expect((heat.min, heat.max), (35, 50));
      await tapText(tester, 'Save changes');
      final saved = backend.writes.last.$2! as LabSettings;
      expect((saved.smokeAlarmMv, saved.heatAlarmC), (1200, 45));
    });

    final pages = {
      UserRole.administrator: [
        'History & reports', 'Equipment health', 'Laboratory', 'People', //
        'Devices', 'Thresholds', 'Notifications', 'Demo mode', //
        'Booking requests',
      ],
      UserRole.technician: ['History & reports', 'Equipment health', 'People'],
      UserRole.viewer: <String>[],
      UserRole.student: <String>[],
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
}
