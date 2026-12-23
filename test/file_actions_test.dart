import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:lab_monitoring_system/logic/json_answer.dart';
import 'package:lab_monitoring_system/widgets/file_actions.dart';

void main() {
  group('showWaiting', () {
    Future<Object> run(
      WidgetTester tester,
      Future<String> Function() work,
    ) async {
      late BuildContext context;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (c) {
              context = c;
              return const Text('page');
            },
          ),
        ),
      );
      final done = showWaiting(context, 'Reading…', () async {
        await Future<void>.delayed(const Duration(seconds: 1));
        return work();
      }).then<Object>((v) => v, onError: (Object e) => e);
      await tester.pump();
      expect(find.text('Reading…'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Reading…'), findsNothing);
      expect(find.text('page'), findsOneWidget);
      return done;
    }

    testWidgets('gives the answer and closes', (tester) async {
      expect(await run(tester, () async => 'read'), 'read');
    });

    testWidgets('closes when the work fails too', (tester) async {
      final result = await run(tester, () async => throw StateError('camera'));
      expect(result, isA<StateError>());
    });
  });

  test('words around the AI answer are left out', () {
    expect(jsonInAnswer('Here it is: {"a":{"b":1}} Done.'), {
      'a': {'b': 1},
    });
    expect(() => jsonInAnswer('Sorry, no.'), throwsFormatException);
  });
}
