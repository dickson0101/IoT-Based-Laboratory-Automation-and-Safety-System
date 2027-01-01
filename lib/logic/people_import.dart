import '../data/notify_store.dart';
import '../models/lab_models.dart';
import 'json_answer.dart';

/// One person to add, read from a file or a photo.
class PersonRow {
  const PersonRow({
    required this.name,
    required this.email,
    required this.role,
    this.phone = '',
  });

  final String name;
  final String email;
  final UserRole role;
  final String phone;

  PersonRow copyWith({
    String? name,
    String? email,
    UserRole? role,
    String? phone,
  }) => PersonRow(
    name: name ?? this.name,
    email: email ?? this.email,
    role: role ?? this.role,
    phone: phone ?? this.phone,
  );

  /// What is wrong with it, or null.
  String? get problem {
    if (name.trim().isEmpty) return 'No name.';
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email.trim())) {
      return 'No valid email.';
    }
    if (NotifyList.phoneProblem(phone) != null) {
      return 'Phone is not a Malaysian mobile number.';
    }
    return null;
  }
}

/// People from a CSV or Excel sheet, or from a photo of a printed list.
///
/// Columns: name, email, role, phone, in any order when there is a header
/// row; in that order when there is none. Roles: admin, staff (lecturer and
/// technician mean staff too) or student; anything else is a student, the
/// least access.
class PeopleImport {
  const PeopleImport._();

  static const header = 'name,email,role,phone';

  static String template() =>
      '$header\n'
      'Nur Aisyah,aisyah@example.edu.my,student,60123456789\n'
      'Dr. Lim,lim@example.edu.my,lecturer,\n'
      'Encik Faizal,faizal@example.edu.my,technician,60198765432\n';

  /// The same, for Excel.
  static List<List<String>> templateRows() =>
      splitCsv(template()).skip(1).toList();

  static UserRole roleFrom(String text) {
    final t = text.trim().toLowerCase();
    if (t.startsWith('admin')) return UserRole.administrator;
    if (t.startsWith('tech')) return UserRole.technician;
    if (t.startsWith('lect') ||
        t == 'viewer' ||
        t.startsWith('teach') ||
        t.startsWith('staff')) {
      return UserRole.viewer;
    }
    return UserRole.student;
  }

  /// Rows of cells (from CSV or Excel) as people. Empty rows are skipped.
  static List<PersonRow> fromTable(List<List<String>> table) {
    final rows = [
      for (final r in table)
        if (r.any((c) => c.trim().isNotEmpty)) [for (final c in r) c.trim()],
    ];
    if (rows.isEmpty) return const [];
    var columns = {'name': 0, 'email': 1, 'role': 2, 'phone': 3};
    final first = [for (final c in rows.first) c.toLowerCase()];
    if (first.contains('name') || first.contains('email')) {
      columns = {
        for (final key in ['name', 'email', 'role', 'phone'])
          key: first.indexWhere((c) => c.startsWith(key)),
      };
      rows.removeAt(0);
    }
    String cell(List<String> r, String key) {
      final i = columns[key] ?? -1;
      return i >= 0 && i < r.length ? r[i] : '';
    }

    return [
      for (final r in rows)
        PersonRow(
          name: cell(r, 'name'),
          email: cell(r, 'email').toLowerCase(),
          role: roleFrom(cell(r, 'role')),
          phone: cell(r, 'phone'),
        ),
    ];
  }

  /// CSV text as rows of cells, honouring "quoted, cells".
  static List<List<String>> splitCsv(String text) {
    final rows = <List<String>>[];
    for (final raw in text.replaceAll('\r\n', '\n').split('\n')) {
      final line = raw.replaceAll('﻿', '');
      if (line.trim().isEmpty) continue;
      final cells = <String>[];
      final cell = StringBuffer();
      var quoted = false;
      for (var i = 0; i < line.length; i++) {
        final c = line[i];
        if (quoted) {
          if (c == '"' && i + 1 < line.length && line[i + 1] == '"') {
            cell.write('"');
            i++;
          } else if (c == '"') {
            quoted = false;
          } else {
            cell.write(c);
          }
        } else if (c == '"') {
          quoted = true;
        } else if (c == ',') {
          cells.add(cell.toString());
          cell.clear();
        } else {
          cell.write(c);
        }
      }
      cells.add(cell.toString());
      rows.add(cells);
    }
    return rows;
  }

  /// What the language model is asked about a photo of a list of people.
  static String prompt(String layout) => '''
You read a printed or handwritten list of people for a university laboratory. Below is the text found in a photo of it, one piece per line with its position (x and y from 0 to 1000).

List every person. Pieces on the same line (similar y) belong to one person.

Answer with JSON only: {"people":[{"name":"Nur Aisyah","email":"aisyah@example.edu.my","role":"student","phone":""}]}
- role is admin, lecturer, staff or student when the list says so, else "".
- email and phone exactly as written, else "". Never invent one.
- Leave out titles, headings and column names.

Text found:
$layout''';

  static List<PersonRow> fromAnswer(String answer) {
    final json = jsonInAnswer(answer);
    final people = json is Map ? json['people'] : null;
    String cell(Object? v) => v == null ? '' : '$v'.trim();
    return [
      if (people is List)
        for (final p in people)
          if (p is Map)
            PersonRow(
              name: cell(p['name']),
              email: cell(p['email']).toLowerCase(),
              role: roleFrom(cell(p['role'])),
              phone: cell(p['phone']),
            ),
    ];
  }
}
