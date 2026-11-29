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

  test('email addresses are checked', () {
    expect(NotifyList.cleanEmail(' a@b.co '), 'a@b.co');
    expect(NotifyList.cleanEmail('not an email'), isNull);
    expect(NotifyList.cleanEmail('a@b'), isNull);
  });

  testWidgets('an administrator ticks staff and lecturers, never students', (
    tester,
  ) async {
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
          role: UserRole.technician,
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
    expect(find.text('Example Technician'), findsOneWidget);
    expect(find.text('Example Student'), findsNothing);
    expect(find.text('Email'), findsOneWidget);
    expect(find.text('WhatsApp'), findsOneWidget);
    // Without a phone in the profile, WhatsApp cannot be ticked.
    final switches = tester.widgetList<Switch>(find.byType(Switch)).toList();
    expect(switches.where((s) => s.onChanged == null).length, 3);
    expect(find.text('Save'), findsOneWidget);
  });

  testWidgets('others are told only an administrator sets them', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(
        exampleLab(role: UserRole.technician),
        const NotificationSettingsScreen(preview: NotifyList()),
      ),
    );
    await tester.pump();
    expect(find.text('Set by an administrator'), findsOneWidget);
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
        ),
      ]);
    await tester.pumpWidget(host(lab, const AlertReportScreen(alertId: 'n1')));
    expect(find.text('Accepted by EmailJS'), findsOneWidget);
    expect(find.text('Failed after 3 tries'), findsOneWidget);
    expect(find.textContaining('Delivered'), findsNothing);
  });
}
