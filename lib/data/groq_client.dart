import 'dart:convert';

import 'package:http/http.dart' as http;

/// What went wrong asking Groq, in words a person can act on.
class GroqException implements Exception {
  const GroqException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Groq's chat API, for turning text into structured answers.
///
/// The key is given when the app is built, from a file kept out of Git:
///
///     flutter build apk --dart-define-from-file=app_secrets.json
///
/// It still ends up inside the APK, where someone determined could find it,
/// so use a key made only for this app; the worst it allows is using up its
/// free allowance, and it can be deleted and replaced at console.groq.com.
class GroqClient {
  GroqClient({http.Client? client, String? key})
    : _client = client ?? http.Client(),
      _key = key ?? _builtInKey;

  final http.Client _client;
  final String _key;

  static const String _builtInKey = String.fromEnvironment('GROQ_API_KEY');
  static const String model = String.fromEnvironment(
    'GROQ_MODEL',
    // llama-3.3-70b-versatile was withdrawn by 2026-11-27; this one read a
    // test timetable correctly in about 3 seconds.
    defaultValue: 'openai/gpt-oss-120b',
  );
  static final Uri _endpoint = Uri.parse(
    'https://api.groq.com/openai/v1/chat/completions',
  );

  /// False when the app was built without a key.
  static bool get configured => _builtInKey.isNotEmpty;

  /// The model's answer to [prompt], asked for as a JSON object.
  Future<String> askForJson(String prompt) => _ask(prompt, model);

  Future<String> _ask(Object content, String model) async {
    if (_key.isEmpty) {
      throw const GroqException(
        'AI is not set up: this app was built without a Groq key.',
      );
    }
    final http.Response response;
    try {
      response = await _client
          .post(
            _endpoint,
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $_key',
            },
            body: jsonEncode({
              'model': model,
              'messages': [
                {'role': 'user', 'content': content},
              ],
              'temperature': 0,
              'response_format': {'type': 'json_object'},
            }),
          )
          .timeout(const Duration(seconds: 45));
    } catch (_) {
      throw const GroqException(
        'Could not reach Groq. Check the internet connection and try again.',
      );
    }
    switch (response.statusCode) {
      case 200:
        break;
      case 401 || 403:
        throw const GroqException('Groq refused the key. Make a new one.');
      case 429:
        throw const GroqException(
          "Groq's free limit is used up for now. Try again in a minute.",
        );
      default:
        throw GroqException('Groq could not answer (${response.statusCode}).');
    }
    Object? reply;
    final json = jsonDecode(utf8.decode(response.bodyBytes));
    if (json is Map) {
      final choices = json['choices'];
      final first = choices is List && choices.isNotEmpty
          ? choices.first
          : null;
      final message = first is Map ? first['message'] : null;
      reply = message is Map ? message['content'] : null;
    }
    if (reply is! String || reply.trim().isEmpty) {
      throw const GroqException('Groq gave an empty answer. Try again.');
    }
    return reply;
  }
}
