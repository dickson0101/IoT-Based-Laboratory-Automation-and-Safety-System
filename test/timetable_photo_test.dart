import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lab_monitoring_system/data/groq_client.dart';
import 'package:lab_monitoring_system/logic/timetable_csv.dart';
import 'package:lab_monitoring_system/logic/timetable_photo.dart';

void main() {
  group('Timetable photo', () {
    test('text is listed top to bottom, left to right, scaled to 0-1000', () {
      final layout = TimetablePhoto.describeLayout(const [
        FoundText('Tuesday', 100, 300, 300, 340),
        FoundText('09:00', 400, 100, 500, 140),
        FoundText('Monday', 100, 200, 300, 240),
        FoundText('   ', 0, 0, 10, 10),
        FoundText('11:00', 900, 100, 1100, 140),
      ]);

      expect(layout.split('\n'), [
        '[x 300-400, y 0-167] 09:00',
        '[x 800-1000, y 0-167] 11:00',
        '[x 0-200, y 417-583] Monday',
        '[x 0-200, y 833-1000] Tuesday',
      ]);
    });

    test('the prompt carries the text and asks for JSON only', () {
      final prompt = TimetablePhoto.prompt('[x 0-200, y 0-100] Monday');
      expect(prompt, contains('[x 0-200, y 0-100] Monday'));
      expect(prompt, contains('Answer with JSON only'));
      expect(prompt, contains('Never invent a name'));
    });

    test('an answer becomes rows in the CSV column order', () {
      final found = TimetablePhoto.parseAnswer('''
Here you go:
{"classes":[
  {"day":"Monday","start":"09:00","end":"11:00","subject":"Embedded Systems","lecturer":"Dr. Irene","group":"ES-3A"},
  {"day":"Wednesday","start":"14:00","end":"17:00","subject":"Networks Lab"}
],"note":"Wednesday's lecturer was unreadable."}''');

      expect(found.rows, [
        [
          'Monday',
          '09:00',
          '11:00',
          'Embedded Systems',
          'Dr. Irene',
          'ES-3A',
          '',
        ],
        ['Wednesday', '14:00', '17:00', 'Networks Lab', '', '', ''],
      ]);
      expect(found.note, "Wednesday's lecturer was unreadable.");
    });

    test('an empty note is no note, and junk is an error', () {
      expect(
        TimetablePhoto.parseAnswer('{"classes":[],"note":""}').note,
        isNull,
      );
      expect(
        () => TimetablePhoto.parseAnswer('sorry, no idea'),
        throwsFormatException,
      );
    });

    test('rows go through the same check as a CSV file', () {
      final result = TimetableCsv.parse(
        TimetableCsv.fromRows([
          ['Monday', '09:00', '11:00', 'Embedded, Systems', 'Dr. Irene', ''],
          ['Funday', '09:00', '11:00', 'Nothing', 'Nobody', ''],
          ['Tuesday', '14:00', '13:00', 'Backwards', 'Nobody', ''],
        ]),
        room: 'Lab B03',
      );

      expect(result.count, 1);
      expect(result.schedule[0]!.single.subject, 'Embedded, Systems');
      expect(result.problems, hasLength(2));
    });
  });

  group('Groq client', () {
    http.Response reply(Object body, [int status = 200]) =>
        http.Response(jsonEncode(body), status);

    test('sends the prompt with the key and returns the answer', () async {
      late http.Request sent;
      final client = GroqClient(
        key: 'test-key',
        client: MockClient((request) async {
          sent = request;
          return reply({
            'choices': [
              {
                'message': {'content': '{"classes":[]}'},
              },
            ],
          });
        }),
      );

      expect(await client.askForJson('hello'), '{"classes":[]}');
      expect(sent.headers['Authorization'], 'Bearer test-key');
      final body = jsonDecode(sent.body) as Map;
      expect(body['response_format'], {'type': 'json_object'});
      expect((body['messages'] as List).single['content'], 'hello');
    });

    test('says plainly when the free limit is used up', () async {
      final client = GroqClient(
        key: 'test-key',
        client: MockClient((_) async => reply({'error': 'rate'}, 429)),
      );
      await expectLater(
        client.askForJson('hello'),
        throwsA(
          isA<GroqException>().having(
            (e) => e.message,
            'message',
            contains('free limit'),
          ),
        ),
      );
    });

    test('without a key nothing is sent', () async {
      var calls = 0;
      final client = GroqClient(
        key: '',
        client: MockClient((_) async {
          calls++;
          return reply({});
        }),
      );
      await expectLater(
        client.askForJson('hello'),
        throwsA(isA<GroqException>()),
      );
      expect(calls, 0);
    });
  });
}
