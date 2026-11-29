import 'dart:convert';
import 'dart:typed_data';

import 'package:excel/excel.dart';

import '../logic/people_import.dart';

/// The cells of the first sheet of an Excel file (.xlsx), or of a CSV file,
/// as text, row by row.
List<List<String>> readSheet(Uint8List bytes, {required bool excel}) {
  if (!excel) {
    return PeopleImport.splitCsv(utf8.decode(bytes, allowMalformed: true));
  }
  final book = Excel.decodeBytes(bytes);
  if (book.tables.isEmpty) return const [];
  final sheet = book.tables.values.first;
  return [
    for (final row in sheet.rows)
      [for (final cell in row) cell?.value?.toString().trim() ?? ''],
  ];
}
