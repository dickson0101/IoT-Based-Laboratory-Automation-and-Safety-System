import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lab_monitoring_system/data/offline_watch.dart';
import 'package:lab_monitoring_system/data/phone_alerts.dart';

void main() {
  final start = DateTime.utc(2026, 12, 29, 9);
  Map<String, dynamic> live(
    DateTime at, {
    bool demo = false,
    String state = 'normal',
  }) => {
    'updatedAt': Timestamp.fromDate(at),
    'demo': {'active': demo},
    'safety': {'state': state},
  };
  DateTime after(int seconds) => start.add(Duration(seconds: seconds));

  group('When the board counts as offline', () {
    test('after 60 seconds, once', () {
      final c = OfflineClock();
      expect(c.overdue(start), isFalse);
      expect(c.upload(live(start), start), isTrue);
      expect(c.overdue(after(60)), isFalse);
      expect(c.overdue(after(61)), isTrue);
      c.reported();
      expect(c.overdue(after(500)), isFalse);
      expect(c.upload(live(after(600)), after(600)), isTrue);
      expect(c.overdue(after(661)), isTrue);
    });

    test('after 20 seconds in demo mode, but not during an alarm', () {
      final c = OfflineClock()..upload(live(start, demo: true), start);
      expect(c.overdue(after(20)), isFalse);
      expect(c.overdue(after(21)), isTrue);
      c.upload(live(after(1), demo: true, state: 'confirmed'), after(1));
      expect(c.overdue(after(30)), isFalse);
      expect(c.overdue(after(62)), isTrue);
    });

    test('the same upload read again is not a new one', () {
      final c = OfflineClock()..upload(live(start), start);
      expect(c.upload(live(start), after(50)), isFalse);
      expect(c.overdue(after(61)), isTrue);
    });

    test('a phone with a wrong clock is no reason', () {
      final wrong = start.add(const Duration(hours: 5));
      final c = OfflineClock()..upload(live(start), wrong);
      expect(c.overdue(wrong.add(const Duration(seconds: 30))), isFalse);
    });
  });

  test('the message says since when, in lab time', () {
    final (subject, text) = offlineMessage(
      lab: 'Lab B-03',
      lastSeen: start,
      demo: true,
    );
    expect(subject, '[Demo] Board offline: Lab B-03');
    expect(text, startsWith('The board in Lab B-03'));
    expect(text, contains('17:00 on 2026-12-29'));
  });

  group('Everybody hears about it', () {
    test('offline and back online', () {
      for (final role in ['administrator', 'technician', 'viewer', 'student']) {
        final d = {'kind': 'offline', 'category': 'connectivity'};
        expect(alarmToTell({...d, 'stage': 'fault'}, role: role), 'offline');
        expect(alarmToTell({...d, 'stage': 'recovered'}, role: role), 'online');
      }
    });

    test('the words', () {
      expect(
        boardNotice({'stage': 'fault', 'demo': true}).$1,
        'Demo: Board offline',
      );
      expect(boardNotice({'stage': 'recovered'}).$1, 'Board back online');
    });
  });

  group('Sending', () {
    const keys = MessageKeys(
      emailService: 's',
      emailTemplate: 't',
      emailPublic: 'pub',
      emailPrivate: 'priv',
      whatsappInstance: 'https://api.ultramsg.com/instance123/',
      whatsappToken: 'tok',
    );

    test('email goes to EmailJS as the board sends it', () async {
      late http.Request sent;
      final s = MessageSender(
        keys,
        MockClient((r) async {
          sent = r;
          return http.Response('OK', 200);
        }),
      );
      expect(await s.email(['a@x.test', 'b@x.test'], 'S', 'T'), isNull);
      final body = jsonDecode(sent.body) as Map<String, dynamic>;
      expect(sent.url.host, 'api.emailjs.com');
      expect(body['accessToken'], 'priv');
      expect(body['template_params'], {
        'to_email': 'a@x.test,b@x.test',
        'subject': 'S',
        'message': 'T',
      });
    });

    test('WhatsApp counts only when UltraMsg says sent', () async {
      var answer = '{"sent":"true","message":"ok"}';
      late http.Request sent;
      final s = MessageSender(
        keys,
        MockClient((r) async {
          sent = r;
          return http.Response(answer, 200);
        }),
      );
      expect(await s.whatsapp('60123456789', 'T'), isNull);
      expect(sent.url.path, '/instance123/messages/chat');
      expect(sent.bodyFields['to'], '60123456789');
      answer = '{"error":"instance stopped"}';
      expect(await s.whatsapp('60123456789', 'T'), contains('stopped'));
    });

    test('a failure never shows the keys', () async {
      final s = MessageSender(
        keys,
        MockClient((r) async => throw http.ClientException('tok', r.url)),
      );
      expect(await s.whatsapp('60123456789', 'T'), 'No connection');
      final none = MessageSender(
        const MessageKeys(),
        MockClient((r) async => http.Response('', 200)),
      );
      expect(await none.email(['a@x.test'], 'S', 'T'), contains('keys'));
    });
  });
}
