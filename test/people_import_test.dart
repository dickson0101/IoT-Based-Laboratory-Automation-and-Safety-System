import 'dart:convert';
import 'dart:typed_data';

import 'package:excel/excel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lab_monitoring_system/data/sheet_file.dart';
import 'package:lab_monitoring_system/logic/history_export.dart';
import 'package:lab_monitoring_system/logic/people_import.dart';
import 'package:lab_monitoring_system/models/lab_models.dart';
import 'package:lab_monitoring_system/screens/people_import_screen.dart';
import 'package:lab_monitoring_system/screens/people_screen.dart';
import 'package:lab_monitoring_system/state/lab_state.dart';

import 'support/example_lab.dart';

void main() {
  test('roles in plain words; unknown is the least access', () {
    expect(PeopleImport.roleFrom('Admin'), UserRole.administrator);
    expect(PeopleImport.roleFrom('lecturer'), UserRole.viewer);
    expect(PeopleImport.roleFrom('Staff'), UserRole.viewer);
    expect(PeopleImport.roleFrom('technician'), UserRole.technician);
    expect(PeopleImport.roleFrom('Tech'), UserRole.technician);
    expect(PeopleImport.roleFrom(''), UserRole.student);
    expect(PeopleImport.roleFrom('boss'), UserRole.student);
  });

  test('a CSV with a header in any order', () {
    final rows = PeopleImport.fromTable(
      PeopleImport.splitCsv(
        'Email,Name,Phone,Role\n'
        'A@Example.edu,"Lim, Ah Kow",60123,lecturer\n'
        '\n'
        'b@example.edu,Siti,,\n',
      ),
    );
    expect(rows, hasLength(2));
    expect(rows[0].name, 'Lim, Ah Kow');
    expect(rows[0].email, 'a@example.edu');
    expect(rows[0].role, UserRole.viewer);
    expect(rows[1].role, UserRole.student);
    expect(rows[1].problem, isNull);
  });

  test('no header: name, email, role, phone; bad rows say why', () {
    final rows = PeopleImport.fromTable([
      ['Ali', 'ali@example.edu', 'staff', ''],
      ['', 'x@example.edu', '', ''],
      ['Bob', 'not-an-email', '', ''],
    ]);
    expect(rows[0].role, UserRole.viewer);
    expect(rows[1].problem, 'No name.');
    expect(rows[2].problem, 'No valid email.');
  });

  test('an Excel file reads like a CSV', () {
    final book = Excel.createExcel();
    final sheet = book[book.getDefaultSheet()!];
    sheet.appendRow([
      TextCellValue('name'),
      TextCellValue('email'),
      TextCellValue('role'),
    ]);
    sheet.appendRow([
      TextCellValue('Mei'),
      TextCellValue('mei@example.edu'),
      TextCellValue('admin'),
    ]);
    final bytes = Uint8List.fromList(book.encode()!);
    final rows = PeopleImport.fromTable(readSheet(bytes, excel: true));
    expect(rows.single.name, 'Mei');
    expect(rows.single.role, UserRole.administrator);
    expect(
      PeopleImport.fromTable(
        readSheet(utf8.encode(PeopleImport.template()), excel: false),
      ),
      hasLength(3),
    );
  });

  test('a photo answer becomes people, never invented', () {
    final rows = PeopleImport.fromAnswer(
      '{"people":[{"name":"Aisyah","email":"AISYAH@x.edu","role":"student","phone":""},'
      '{"name":"Dr. Tan","email":"","role":"lecturer"}]}',
    );
    expect(rows[0].email, 'aisyah@x.edu');
    expect(rows[1].role, UserRole.viewer);
    expect(rows[1].problem, 'No valid email.');
    expect(() => PeopleImport.fromAnswer('no'), throwsFormatException);
  });

  test('the Excel template comes back as the same people', () {
    final bytes = HistoryExport.excel(
      'People',
      PeopleImport.header.split(','),
      PeopleImport.templateRows(),
    );
    final rows = PeopleImport.fromTable(readSheet(bytes, excel: true));
    expect(rows.map((r) => r.role), [
      UserRole.student,
      UserRole.viewer,
      UserRole.technician,
    ]);
    expect(rows.first.phone, '60123456789');
    expect(rows.every((r) => r.problem == null), isTrue);
  });

  testWidgets('the template can be Excel or CSV', (tester) async {
    await tester.pumpWidget(
      LabScope(
        state: exampleLab(),
        child: const MaterialApp(home: PeopleScreen()),
      ),
    );
    await tester.tap(find.text('Download template'));
    await tester.pumpAndSettle();
    expect(find.text('Excel template (.xlsx)'), findsOneWidget);
    expect(find.text('CSV template (.csv)'), findsOneWidget);
  });

  testWidgets('People has a tab per role with counts', (tester) async {
    await tester.pumpWidget(
      LabScope(
        state: exampleLab(),
        child: const MaterialApp(home: PeopleScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Admin 1'), findsOneWidget);
    expect(find.text('Lecturer 1'), findsOneWidget);
    expect(find.text('Technician 1'), findsOneWidget);
    expect(find.text('Student 1'), findsOneWidget);
    expect(find.text('CSV / Excel'), findsOneWidget);
    expect(find.text('From a photo'), findsOneWidget);
    await tester.tap(find.text('Student 1'));
    await tester.pumpAndSettle();
    expect(find.text('Example Student'), findsOneWidget);
  });

  testWidgets('the check page needs a starting password', (tester) async {
    await tester.pumpWidget(
      LabScope(
        state: exampleLab(),
        child: const MaterialApp(
          home: PeopleImportScreen(
            rows: [
              PersonRow(
                name: 'Ali',
                email: 'ali@x.edu',
                role: UserRole.student,
              ),
              PersonRow(name: '', email: 'y@x.edu', role: UserRole.student),
            ],
          ),
        ),
      ),
    );
    final add = find.widgetWithText(FilledButton, 'Add 1 person');
    expect(tester.widget<FilledButton>(add).onPressed, isNull);
    await tester.enterText(find.byType(TextField), 'secret1');
    await tester.pump();
    expect(tester.widget<FilledButton>(add).onPressed, isNotNull);
    expect(find.textContaining('It will be skipped'), findsOneWidget);
  });
}
