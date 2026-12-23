import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lab_monitoring_system/logic/lab_time.dart';
import 'package:lab_monitoring_system/screens/timetable_screen.dart';
import 'package:lab_monitoring_system/state/lab_state.dart';
import 'package:lab_monitoring_system/theme/app_theme.dart';
import 'package:lab_monitoring_system/widgets/agenda_row.dart';

import 'support/example_lab.dart';

void main() {
  test('the timetable clock is 24-hour', () {
    expect(LabTime.hm(9 * 60), '9:00');
    expect(LabTime.hm(15 * 60 + 42), '15:42');
    expect(LabTime.hm(0), '0:00');
    expect(LabTime.span(9 * 60, 11 * 60), '9:00–11:00');
  });

  testWidgets('Schedule says each time one way and "Now" once', (tester) async {
    tester.view.physicalSize = const Size(412, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      LabScope(
        state: exampleLab(status: exampleStatus(manual: true)),
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const TimetableScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final words = [
      for (final t in tester.widgetList<Text>(find.byType(Text)))
        t.data ?? t.textSpan?.toPlainText() ?? '',
      for (final t in tester.widgetList<RichText>(find.byType(RichText)))
        t.text.toPlainText(),
    ];
    // No am/pm beside the 24-hour hour lines.
    expect(words.where((w) => RegExp(r'\d (am|pm)\b').hasMatch(w)), isEmpty);
    // The list's rows say what they are once, and never "Now": the red
    // line on the week says that.
    final rows = find.byType(AgendaRow);
    expect(rows, findsWidgets);
    expect(find.descendant(of: rows, matching: find.text('Now')), findsNothing);
    // "Now" only beside the red line on the grid.
    expect(tester.widgetList(find.text('Now')).length, lessThanOrEqualTo(1));
  });
}
