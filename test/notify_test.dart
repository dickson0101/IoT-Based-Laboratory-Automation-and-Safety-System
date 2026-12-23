import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lab_monitoring_system/data/notify_store.dart';
import 'package:lab_monitoring_system/models/lab_records.dart';
import 'package:lab_monitoring_system/screens/alert_report_screen.dart';
import 'package:lab_monitoring_system/screens/notification_settings_screen.dart';
import 'package:lab_monitoring_system/state/lab_state.dart';
import 'package:lab_monitoring_system/models/lab_models.dart';

import 'support/example_lab.dart';

Widget host(LabState lab, Widget child) => MaterialApp(
  home: LabScope(state: lab, child: child),
);

void main() {
  test('phone numbers keep digits and gain the country code', () {
    expect(NotifyList.cleanPhone('+60 12-345 6789'), '60123456789');
    expect(NotifyList.cleanPhone('012-345 6789'), '60123456789');
    expect(NotifyList.cleanPhone('12345'), isNull);
    expect(NotifyList.cleanPhone('call me'), isNull);
  });

  test('only a Malaysian mobile number is accepted', () {
    expect(NotifyList.cleanPhone('011-2345 6789'), '601123456789');
    expect(NotifyList.cleanPhone('+6019 876 5432'), '60198765432');
    expect(NotifyList.cleanPhone('(012) 345-6789'), '60123456789');
    // Foreign, landline, too short, too long, or made up.
    expect(NotifyList.cleanPhone('+65 9123 4567'), isNull);
    expect(NotifyList.cleanPhone('+1 415 555 0100'), isNull);
    expect(NotifyList.cleanPhone('03-1234 5678'), isNull);
    expect(NotifyList.cleanPhone('012-345 678'), isNull);
    expect(NotifyList.cleanPhone('012-3456 78901'), isNull);
    expect(NotifyList.cleanPhone('00000000000'), isNull);
    expect(NotifyList.phoneProblem(''), isNull);
    expect(NotifyList.phoneProblem('12'), NotifyList.phoneHint);
  });

  test('a profile is saved only with a Malaysian mobile, as digits', () async {
    final backend = FakeBackend();
    final lab = exampleLab(backend: backend);
    final someone = person(UserRole.student);
    expect(
      await lab.saveUser(someone.copyWith(phone: '+65 9123 4567')),
      NotifyList.phoneHint,
    );
    expect(backend.writes, isEmpty);
    expect(await lab.saveUser(someone.copyWith(phone: '012-345 6789')), isNull);
    expect((backend.writes.single.$2! as LabUser).phone, '60123456789');
  });

  test('email addresses are checked', () {
    expect(NotifyList.cleanEmail(' a@b.co '), 'a@b.co');
    expect(NotifyList.cleanEmail('not an email'), isNull);
    expect(NotifyList.cleanEmail('a@b'), isNull);
  });

  testWidgets(
    'an administrator ticks staff, technicians and administrators, never students',
    (tester) async {
      tester.view.physicalSize = const Size(900, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final lab = exampleLab()
        ..applyUsers([
          for (final r in UserRole.values) person(r),
          const LabUser(
            id: 'uid-phone',
            name: 'Has A Phone',
            email: 'phone@example.test',
            role: UserRole.viewer,
            phone: '012-345 6789',
          ),
        ]);
      await tester.pumpWidget(
        host(
          lab,
          const NotificationSettingsScreen(
            preview: NotifyList(email: {'uid-viewer'}),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Example Lecturer'), findsOneWidget);
      expect(find.text('Example Administrator'), findsOneWidget);
      expect(find.text('Example Student'), findsNothing);
      expect(find.text('Email'), findsOneWidget);
      expect(find.text('WhatsApp'), findsOneWidget);
      // Without a phone in the profile, WhatsApp cannot be ticked.
      // The phone's own booking notifications are a switch apart.
      final switches = tester
          .widgetList<Switch>(find.byType(Switch))
          .where((s) => s.key != const ValueKey('phoneAlerts'))
          .toList();
      // Administrator, lecturer and technician: none has a phone here.
      expect(switches.where((s) => s.onChanged == null).length, 3);
      expect(find.text('Save'), findsOneWidget);
    },
  );

  testWidgets('others only get the switch for their own phone', (tester) async {
    await tester.pumpWidget(
      host(
        exampleLab(role: UserRole.viewer),
        const NotificationSettingsScreen(preview: NotifyList()),
      ),
    );
    await tester.pump();
    // Only their own phone's switch: no recipients to choose.
    expect(find.text('Background notifications'), findsOneWidget);
    expect(find.text('Save'), findsNothing);
  });

  testWidgets('the report says what the services answered', (tester) async {
    final lab = exampleLab()
      ..applyAlerts([
        AlertItem(
          id: 'n1',
          title: 'Smoke detected',
          category: AlertCategory.safety,
          stage: AlertStage.confirmed,
          occurredAt: exampleNow,
          emailResult: 'accepted',
          whatsappResult: 'failed',
          whatsappWhy: '404 Your instance has been Stopped due to non-payment.',
        ),
      ]);
    await tester.pumpWidget(host(lab, const AlertReportScreen(alertId: 'n1')));
    expect(find.text('Email: sent'), findsOneWidget);
    // A refusal says why, in the service's words, when tapped.
    await tester.tap(find.text('WhatsApp: not sent'));
    await tester.pumpAndSettle();
    expect(
      find.text('404 Your instance has been Stopped due to non-payment.'),
      findsOneWidget,
    );
    expect(find.textContaining('Delivered'), findsNothing);
  });

  testWidgets('an empty report cannot be saved', (tester) async {
    final lab = exampleLab()
      ..applyAlerts([
        AlertItem(
          id: 'n2',
          title: 'Gas detected',
          category: AlertCategory.safety,
          stage: AlertStage.checked,
          occurredAt: exampleNow,
          closedAt: exampleNow,
          outcome: CheckOutcome.test,
          raisedBy: 'Ming',
        ),
      ]);
    await tester.pumpWidget(host(lab, const AlertReportScreen(alertId: 'n2')));
    await tester.pump();
    Finder save() => find.widgetWithText(FilledButton, 'Save report');
    await tester.scrollUntilVisible(
      save(),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(tester.widget<FilledButton>(save()).onPressed, isNull);
    await tester.enterText(find.byType(TextField), '   ');
    await tester.pump();
    expect(tester.widget<FilledButton>(save()).onPressed, isNull);
    await tester.enterText(find.byType(TextField), 'Sensor tested.');
    await tester.pump();
    expect(tester.widget<FilledButton>(save()).onPressed, isNotNull);
    // A raise later closed as a test makes no claim that a problem was real.
    expect(find.text('a real problem was found'), findsNothing);
    expect(find.text('Raised to High'), findsOneWidget);
  });
}
