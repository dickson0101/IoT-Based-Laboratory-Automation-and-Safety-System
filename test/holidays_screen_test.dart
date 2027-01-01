import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lab_monitoring_system/models/lab_models.dart';
import 'package:lab_monitoring_system/models/lab_records.dart';
import 'package:lab_monitoring_system/screens/holidays_screen.dart';
import 'package:lab_monitoring_system/state/lab_state.dart';

import 'support/example_lab.dart';

void main() {
  Holiday day(String id, String name, String date) =>
      Holiday(id: id, name: name, from: date, to: date);

  Future<FakeBackend> open(
    WidgetTester tester, {
    UserRole role = UserRole.administrator,
  }) async {
    final backend = FakeBackend();
    final lab = exampleLab(role: role, backend: backend)
      ..applyHolidays([
        day('old', 'Deepavali', '2026-11-08'),
        day('a', 'Christmas Day', '2026-12-25'),
        day('b', 'Thaipusam', '2027-01-22'),
        day('c', 'Labour Day', '2027-05-01'),
      ]);
    await tester.pumpWidget(
      LabScope(
        state: lab,
        child: const MaterialApp(home: HolidaysScreen()),
      ),
    );
    return backend;
  }

  Finder tip(String text) => find.byTooltip(text);

  testWidgets('hold one, tap others, delete them together', (tester) async {
    final backend = await open(tester);
    await tester.tap(find.text('Christmas Day'));
    await tester.pump();
    expect(tip('Delete chosen'), findsNothing); // a tap alone chooses nothing
    await tester.longPress(find.text('Christmas Day'));
    await tester.pump();
    await tester.tap(find.text('Thaipusam'));
    await tester.pump();
    expect(find.text('2 chosen'), findsOneWidget);
    await tester.tap(tip('Delete chosen'));
    await tester.pumpAndSettle();
    expect(find.text('Delete 2 closed days?'), findsOneWidget);
    expect(backend.writes, isEmpty); // asked first
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(backend.writes, [('remove holiday', 'a'), ('remove holiday', 'b')]);
    expect(find.text('Holidays and closed days'), findsOneWidget);
  });

  testWidgets('choose all, and leave without deleting', (tester) async {
    final backend = await open(tester);
    await tester.longPress(find.text('Thaipusam'));
    await tester.pump();
    await tester.tap(tip('Choose all'));
    await tester.pump();
    expect(find.text('4 chosen'), findsOneWidget);
    await tester.tap(tip('Stop choosing'));
    await tester.pump();
    expect(find.text('Holidays and closed days'), findsOneWidget);
    expect(backend.writes, isEmpty);
  });

  testWidgets('only an administrator', (tester) async {
    await open(tester, role: UserRole.viewer);
    await tester.longPress(find.text('Thaipusam'));
    await tester.pump();
    expect(tip('Delete chosen'), findsNothing);
  });
}
