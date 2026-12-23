import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lab_monitoring_system/data/camera_records.dart';
import 'package:lab_monitoring_system/models/lab_records.dart';
import 'package:lab_monitoring_system/widgets/alarm_photo_list.dart';

void main() {
  final now = DateTime.utc(2026, 12, 5, 4); // 12:00 noon in the lab
  AlertItem alert(
    String id,
    String title,
    AlertCategory c, {
    CheckOutcome? o,
  }) => AlertItem(
    id: id,
    title: title,
    category: c,
    stage: AlertStage.checked,
    occurredAt: now,
    outcome: o,
  );
  KeptPhoto photo(String id, Duration ago, {bool demo = false}) => KeptPhoto(
    bytes: Uint8List(0),
    takenAt: now.subtract(ago),
    eventId: id,
    demo: demo,
  );

  // 14 photos: 8 gas today, 3 old "smoke" yesterday, 2 heat, 1 demo.
  final photos = [
    for (var i = 0; i < 8; i++) photo('g$i', Duration(minutes: 10 + i)),
    for (var i = 0; i < 3; i++) photo('s$i', Duration(hours: 24 + i)),
    photo('h0', const Duration(days: 3)),
    photo('h1', const Duration(days: 3, hours: 1)),
    photo('d0', const Duration(days: 4), demo: true),
  ];
  final alerts = [
    for (var i = 0; i < 8; i++)
      alert('g$i', 'Gas detected', AlertCategory.safety, o: CheckOutcome.real),
    for (var i = 0; i < 3; i++)
      alert('s$i', 'Smoke detected', AlertCategory.safety),
    alert('h0', 'Too hot', AlertCategory.temperature),
    alert('h1', 'Too hot', AlertCategory.temperature),
  ];

  Future<List<String>> opened(WidgetTester tester) async {
    final ids = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: AlarmPhotoList(
              photos: photos,
              alerts: alerts,
              now: now,
              onOpen: ids.add,
              onEnlarge: (_) {},
            ),
          ),
        ),
      ),
    );
    return ids;
  }

  testWidgets('a long list shows five, grouped by day, then more', (
    tester,
  ) async {
    await opened(tester);
    expect(find.text('All 14'), findsOneWidget);
    expect(find.text('Gas 11'), findsOneWidget); // old smoke counts as gas
    expect(find.text('Heat 2'), findsOneWidget);
    expect(find.text('Tests 1'), findsOneWidget);
    expect(find.text('Today · 8'), findsOneWidget);
    expect(find.text('Gas detected'), findsNWidgets(5));
    expect(find.text('Show more (9)'), findsOneWidget);

    await tester.tap(find.text('Show more (9)'));
    await tester.pumpAndSettle();
    expect(find.text('Yesterday · 3'), findsOneWidget);
    expect(find.text('Smoke detected'), findsNothing); // shown as gas
    expect(find.text('Show less'), findsOneWidget);
    expect(find.textContaining('Show more'), findsNothing);
  });

  testWidgets('a kind shows only its photos; a row opens its alarm', (
    tester,
  ) async {
    final ids = await opened(tester);
    await tester.tap(find.text('Heat 2'));
    await tester.pumpAndSettle();
    expect(find.text('Too hot'), findsNWidgets(2));
    expect(find.text('Gas detected'), findsNothing);
    expect(find.textContaining('Show more'), findsNothing);
    await tester.tap(find.text('Too hot').first);
    expect(ids, ['h0']);

    await tester.tap(find.text('Tests 1'));
    await tester.pumpAndSettle();
    expect(find.text('Demo alarm'), findsOneWidget);
  });

  testWidgets('big text on a narrow phone still fits', (tester) async {
    tester.view.physicalSize = const Size(320, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 1400),
            textScaler: TextScaler.linear(1.6),
          ),
          child: Scaffold(
            body: SingleChildScrollView(
              child: AlarmPhotoList(
                photos: photos,
                alerts: alerts,
                now: now,
                onOpen: (_) {},
                onEnlarge: (_) {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.textContaining('Show more'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
