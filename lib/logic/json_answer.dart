import 'dart:convert';

/// The JSON in an AI answer. The model may put words before or after it, so
/// everything outside the outer braces is left out.
Object? jsonInAnswer(String answer) {
  final start = answer.indexOf('{');
  final end = answer.lastIndexOf('}');
  if (start < 0 || end <= start) {
    throw const FormatException('The answer had no JSON in it.');
  }
  return jsonDecode(answer.substring(start, end + 1));
}
