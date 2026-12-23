import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lab_monitoring_system/logic/lab_time.dart';
import 'package:lab_monitoring_system/models/lab_models.dart';
import 'package:lab_monitoring_system/state/lab_state.dart';
import 'package:lab_monitoring_system/widgets/week_grid.dart';

import 'support/example_lab.dart';

Future<LabState> showGrid(WidgetTester tester, double width) async {
  tester.view.physicalSize = Size(width, 2200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final lab = exampleLab(role: UserRole.student);
  final monday = LabTime.day(lab.labNow);
  await tester.pumpWidget(
    LabScope(
      state: lab,
      child: MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [
              WeekGrid(selected: monday, today: monday, onPick: (_) {}),
            ],
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return lab;
}

void main() {
  testWidgets('tapping a class shows everything about it', (tester) async {
    final lab = await showGrid(tester, 412);
    final entry = lab.classesOn(LabTime.day(lab.labNow)).first;
    await tester.tap(find.text(entry.shortName).first);
    await tester.pumpAndSettle();
    expect(find.textContaining('Every week in'), findsOneWidget);
    expect(find.text(entry.subject), findsWidgets);
    expect(find.textContaining('Lecturer: ${entry.lecturer}'), findsOneWidget);
  });

  testWidgets('a class shows its code, its name and its time', (tester) async {
    final lab = await showGrid(tester, 412);
    lab.applySchedule(const {
      0: [
        ScheduleEntry(
          id: 'a',
          code: 'BTSE2153',
          subject: 'Software Evolution and Maintenance',
          startTime: '9:00 AM',
          endTime: '11:00 AM',
          lecturer: 'Example Lecturer',
          room: 'B-03',
        ),
        // Too short for the name: the code stays, the name gives way.
        ScheduleEntry(
          id: 'b',
          code: 'BTIS3204',
          subject: 'Networks',
          startTime: '2:00 PM',
          endTime: '2:30 PM',
          lecturer: 'Example Lecturer',
          room: 'B-03',
        ),
      ],
    });
    await tester.pumpAndSettle();
    expect(find.text('BTIS3204'), findsOneWidget);
    expect(find.text('Networks'), findsNothing);
    final entry = lab.classesOn(LabTime.day(lab.labNow)).first;
    final code = tester.getRect(find.text(entry.shortName).first);
    final name = tester.getRect(find.text(entry.subject).first);
    final time = tester.getRect(find.text('9:00–11:00').first);
    expect(name.top, greaterThanOrEqualTo(code.bottom));
    expect(time.top, greaterThanOrEqualTo(name.bottom));
  });

  testWidgets('a booking shows who booked it', (tester) async {
    await showGrid(tester, 412);
    await tester.tap(find.text('FYP testing').first);
    await tester.pumpAndSettle();
    expect(find.text('Booking'), findsOneWidget);
    expect(find.text('Booked by Example Student'), findsOneWidget);
  });

  testWidgets('narrow: three days; wide: the whole week', (tester) async {
    await showGrid(tester, 412);
    expect(tester.getRect(find.text('Sun')).left, greaterThan(412));
    await showGrid(tester, 900);
    expect(tester.getRect(find.text('Sun')).right, lessThanOrEqualTo(900));
  });

  testWidgets('sideways: all seven days, with a download', (tester) async {
    tester.view.physicalSize = const Size(800, 400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final lab = exampleLab(role: UserRole.student);
    await tester.pumpWidget(
      LabScope(
        state: lab,
        child: MaterialApp(
          home: WholeWeekPage(selected: LabTime.day(lab.labNow)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Download'), findsOneWidget);
    expect(tester.getRect(find.text('Sun')).right, lessThanOrEqualTo(800));
    expect(find.textContaining('Engineering Lab B-03'), findsOneWidget);
  });

  testWidgets('free times are teal blocks; tapping one books it', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(412, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final lab = exampleLab(role: UserRole.student);
    final monday = LabTime.day(lab.labNow);
    DateTime? booked;
    await tester.pumpWidget(
      LabScope(
        state: lab,
        child: MaterialApp(
          home: Scaffold(
            body: ListView(
              children: [
                WeekGrid(
                  selected: monday,
                  today: monday,
                  onPick: (_) {},
                  onBookFree: (day, range) => booked = day,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Free: tap to book'), findsOneWidget);
    expect(find.text('Now'), findsOneWidget);
    await tester.tap(find.text('Free').first);
    expect(booked, isNotNull);
  });
}
