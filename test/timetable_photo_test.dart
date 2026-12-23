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
        'x300-400 y0-167 09:00',
        'x800-1000 y0-167 11:00',
        'x0-200 y417-583 Monday',
        'x0-200 y833-1000 Tuesday',
      ]);
    });

    test('the lines of one cell become one piece; rows apart stay apart', () {
      final cells = TimetablePhoto.mergeCells(const [
        FoundText('EEE3013', 100, 100, 200, 120),
        FoundText('Embedded Systems', 95, 124, 260, 144),
        FoundText('Dr. Irene', 100, 148, 190, 168),
        // The next hour's cell, a row lower.
        FoundText('EEE3013', 100, 200, 200, 220),
        // Beside it, another day.
        FoundText('Physics', 300, 100, 380, 120),
      ]);
      expect(cells.map((c) => c.text), [
        'EEE3013 / Embedded Systems / Dr. Irene',
        'Physics',
        'EEE3013',
      ]);
      expect(cells.first.bottom, 168);
    });

    test('the short answer form is read too', () {
      final found = TimetablePhoto.parseAnswer(
        '{"classes":[["Monday","09:00","10:00","eee3013","Embedded Systems",'
        '"Dr. Irene","ES-3A","odd"]],"note":""}',
      );
      expect(found.rows.single, [
        'Monday', '09:00', '10:00', 'Embedded Systems', 'Dr. Irene', //
        'ES-3A', 'EEE3013', 'odd',
      ]);
    });

    test('the prompt carries the text and asks for JSON only', () {
      final prompt = TimetablePhoto.prompt('x0-200 y0-100 Monday');
      expect(prompt, contains('x0-200 y0-100 Monday'));
      expect(prompt, contains('Answer with JSON only'));
      expect(prompt, contains('Never invent a name'));
    });

    test('an answer becomes rows in the CSV column order', () {
      final found = TimetablePhoto.parseAnswer('''
Here you go:
{"classes":[
  {"day":"Monday","start":"09:00","end":"11:00","subject":"Embedded Systems","lecturer":"Dr. Irene","group":"ES-3A"},
  {"day":"Wednesday","start":"14:00","end":"17:00","subject":"Networks Lab","weeks":"every"}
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
          '',
        ],
        ['Wednesday', '14:00', '17:00', 'Networks Lab', '', '', '', ''],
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
      expect(body['reasoning_effort'], 'low');
      expect((body['messages'] as List).single['content'], 'hello');
    });

    test('a refused JSON answer is asked again without the check', () async {
      final sent = <Map>[];
      final client = GroqClient(
        key: 'test-key',
        client: MockClient((request) async {
          sent.add(jsonDecode(request.body) as Map);
          if (sent.length == 1) {
            return reply({
              'error': {'code': 'json_validate_failed'},
            }, 400);
          }
          return reply({
            'choices': [
              {
                'message': {'content': 'Here: {"classes":[]}'},
              },
            ],
          });
        }),
      );
      expect(await client.askForJson('hello'), 'Here: {"classes":[]}');
      expect(sent, hasLength(2));
      expect(sent.last.containsKey('response_format'), isFalse);
    });

    test('says how long to wait when the limit is reached', () async {
      final client = GroqClient(
        key: 'test-key',
        client: MockClient(
          (_) async => reply({
            'error': {'message': 'Please try again in 14.8s.'},
          }, 429),
        ),
      );
      await expectLater(
        client.askForJson('hello'),
        throwsA(
          isA<GroqException>().having(
            (e) => e.message,
            'message',
            contains('15 seconds'),
          ),
        ),
      );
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

  test('one cell per hour becomes one class', () {
    // As a timetable with a row per hour shows it: 8-9, 9-10, 10-11.
    final answer = jsonEncode({
      'classes': [
        for (final (a, b) in [
          ('08:00', '09:00'),
          ('09:00', '10:00'),
          ('10:00', '11:00'),
        ])
          {
            'day': 'Monday',
            'start': a,
            'end': b,
            'code': 'AMPU3263',
            'subject': 'Kepimpinan',
            'lecturer': 'Lee Shiau Yun',
            'group': '',
          },
        {
          'day': 'Tuesday',
          'start': '13:00',
          'end': '14:00',
          'code': 'BTIS3204',
          'subject': 'F. Year Project II',
          'lecturer': '',
          'group': '',
        },
        {
          'day': 'Tuesday',
          'start': '14:00',
          'end': '15:00',
          'code': 'BTIS3204',
          'subject': 'F. Year Project II',
          'lecturer': '',
          'group': '',
        },
        {
          'day': 'Tuesday',
          'start': '08:00',
          'end': '09:00',
          'code': 'CMPU3323',
          'subject': 'Intro to Buddhism',
          'lecturer': '',
          'group': '',
        },
        // The same course again later in the day stays apart.
        {
          'day': 'Tuesday',
          'start': '17:00',
          'end': '18:00',
          'code': 'CMPU3323',
          'subject': 'Intro to Buddhism',
          'lecturer': '',
          'group': '',
        },
      ],
      'note': '',
    });
    final rows = TimetablePhoto.parseAnswer(answer).rows;
    expect(
      [for (final r in rows) '${r[0]} ${r[1]}-${r[2]} ${r[6]}'],
      [
        'Monday 08:00-11:00 AMPU3263',
        'Tuesday 08:00-09:00 CMPU3323',
        'Tuesday 13:00-15:00 BTIS3204',
        'Tuesday 17:00-18:00 CMPU3323',
      ],
    );
    expect(rows.first[4], 'Lee Shiau Yun');
  });

  test('the reader is told about one cell per hour', () {
    final p = TimetablePhoto.prompt('x');
    expect(p, contains('one cell per hour row'));
    expect(p, contains('0800 / 0900'));
  });
}
