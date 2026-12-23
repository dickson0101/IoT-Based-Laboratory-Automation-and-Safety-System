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

  Future<http.Response> _post(
    Object content,
    String model, {
    required bool jsonMode,
  }) async {
    try {
      return await _client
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
              // The gpt-oss models think before they answer. Thinking long
              // made them fail the JSON check (400) on a whole timetable;
              // low is quick (about 5 s) and reads it right.
              if (model.startsWith('openai/gpt-oss')) 'reasoning_effort': 'low',
              if (jsonMode) 'response_format': {'type': 'json_object'},
            }),
          )
          .timeout(const Duration(seconds: 45));
    } catch (_) {
      throw const GroqException(
        'Could not reach Groq. Check the internet connection and try again.',
      );
    }
  }

  Future<String> _ask(Object content, String model) async {
    if (_key.isEmpty) {
      throw const GroqException(
        'AI is not set up: this app was built without a Groq key.',
      );
    }
    var response = await _post(content, model, jsonMode: true);
    // Groq checks a JSON-mode answer and refuses it with 400 when the model
    // strayed (a long list can do it). Once more without the check: the
    // callers take the JSON out of the text themselves.
    if (response.statusCode == 400 &&
        utf8.decode(response.bodyBytes).contains('json_validate_failed')) {
      response = await _post(content, model, jsonMode: false);
    }
    // The free plan allows so many tokens a minute: when that is used up,
    // wait the time Groq names (up to half a minute) and try once more.
    if (response.statusCode == 429) {
      final seconds = _waitSeconds(response);
      if (seconds != null && seconds <= 30) {
        await Future<void>.delayed(Duration(seconds: seconds + 1));
        response = await _post(content, model, jsonMode: true);
      }
    }
    final body = utf8.decode(response.bodyBytes);
    // One request bigger than the whole minute's allowance never fits.
    if (response.statusCode == 413 ||
        (response.statusCode == 429 && body.contains('Request too large'))) {
      throw const GroqException(
        'There is too much text in this photo for the free AI plan in one '
        'go. Take a photo of part of the week (for example Monday to '
        'Wednesday), import it, then do the rest.',
      );
    }
    switch (response.statusCode) {
      case 200:
        break;
      case 401 || 403:
        throw const GroqException('Groq refused the key. Make a new one.');
      case 429:
        final seconds = _waitSeconds(response);
        throw GroqException(
          "Groq's free limit is used up for now. Try again in "
          '${seconds == null ? 'a minute' : '$seconds seconds'}.',
        );
      default:
        throw GroqException('Groq could not answer (${response.statusCode}).');
    }
    Object? reply;
    final json = jsonDecode(body);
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

  /// "Please try again in 12.3s" -> 13; also "1m2.5s".
  static int? _waitSeconds(http.Response response) {
    final m = RegExp(r'try again in (?:([0-9]+)m)?([0-9.]+)s')
        .firstMatch(utf8.decode(response.bodyBytes));
    if (m == null) return null;
    final s = double.tryParse(m[2]!);
    if (s == null) return null;
    return int.parse(m[1] ?? '0') * 60 + s.ceil();
  }
}
