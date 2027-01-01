import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../logic/lab_time.dart';
import '../state/lab_state.dart';

/// Decides when the board is offline and when it is back.
///
/// A board with no power or Wi-Fi cannot say so itself, so an administrator's
/// phone watches how old the last upload is. Only the uploads' arrival on this
/// phone is timed: its clock may be wrong.
class OfflineClock {
  /// The time of the board's last upload, by the server's clock.
  DateTime? seen;
  DateTime? _arrived;
  bool _demo = false;
  bool _alarm = false;

  /// Already reported for [seen].
  bool _reported = false;

  bool get demo => _demo;

  Duration get limit =>
      _demo && !_alarm ? LabState.demoOfflineAfter : LabState.offlineAfter;

  /// `status/live` as the server has it. True when it is a new upload.
  bool upload(Map<String, dynamic>? live, DateTime now) {
    final at = switch (live?['updatedAt']) {
      final Timestamp t => t.toDate(),
      _ => null,
    };
    if (at == null || at == seen) return false;
    seen = at;
    _arrived = now;
    _reported = false;
    final demo = live?['demo'];
    _demo = demo is Map && demo['active'] == true;
    final safety = live?['safety'];
    _alarm =
        safety is Map &&
        (safety['state'] == 'confirmed' || safety['state'] == 'clear');
    return true;
  }

  /// Nothing new for longer than [limit], and not reported yet.
  bool overdue(DateTime now) {
    final arrived = _arrived;
    return !_reported && arrived != null && now.difference(arrived) > limit;
  }

  void reported() => _reported = true;
}

/// The record of one time offline: the same id on every phone, so it is
/// written, and its messages sent, only once.
String offlineAlertId(DateTime lastSeen) =>
    'offline-${lastSeen.millisecondsSinceEpoch}';

/// The words of the email (subject and text) and of the WhatsApp message.
(String, String) offlineMessage({
  required String lab,
  required DateTime lastSeen,
  required bool demo,
}) {
  final at = LabTime.wall(lastSeen);
  final when =
      '${LabTime.clock(LabTime.minuteOf(at))} on ${LabTime.key(LabTime.day(at))}';
  return (
    '${demo ? '[Demo] ' : ''}Board offline: $lab',
    'The board in $lab has sent nothing '
        'since $when (lab time). Gas and heat alarms cannot be sent until it '
        'is back. Check its power and Wi-Fi.',
  );
}

/// Watches the board from an administrator's phone, writes the record and
/// sends the email and WhatsApp messages.
class OfflineWatch {
  OfflineWatch({
    required this.lab,
    required this.uid,
    required this.note,
    http.Client? client,
  }) : _client = client ?? http.Client();

  final DocumentReference<Map<String, dynamic>> lab;
  final String uid;
  final Future<void> Function(String what) note;
  final http.Client _client;

  final _clock = OfflineClock();
  final _open = <String>{};
  bool _busy = false;
  DateTime? _checkedAt;

  static const _answer = Duration(seconds: 8);
  static const _tries = 3;

  DocumentReference<Map<String, dynamic>> get _live =>
      lab.collection('status').doc('live');

  Future<void> start() async {
    // Left open by a phone that stopped watching before the board was back.
    try {
      final latest = await lab
          .collection('alerts')
          .orderBy('occurredAt', descending: true)
          .limit(20)
          .get();
      for (final d in latest.docs) {
        if (d.data()['kind'] == 'offline' && d.data()['stage'] == 'fault') {
          _open.add(d.id);
        }
      }
    } catch (error) {
      await note('Old offline records not read: $error');
    }
    _live.snapshots().listen((s) {
      if (!s.metadata.isFromCache) _uploaded(s.data());
    }, onError: (Object e) => note('Board not watched: $e'));
    Timer.periodic(const Duration(seconds: 2), (_) => _look());
  }

  void _uploaded(Map<String, dynamic>? live) {
    if (!_clock.upload(live, DateTime.now())) return;
    final current = offlineAlertId(_clock.seen!);
    for (final id in _open.where((id) => id != current).toList()) {
      _open.remove(id);
      unawaited(_close(id, _clock.seen!));
    }
  }

  Future<void> _close(String id, DateTime back) async {
    try {
      await lab.collection('alerts').doc(id).update({
        'stage': 'recovered',
        'closedAt': Timestamp.fromDate(back),
      });
      await note('The board is back online');
    } catch (error) {
      _open.add(id); // again with the next upload
      debugPrint('Offline record not closed: $error');
    }
  }

  Future<void> _look() async {
    final now = DateTime.now();
    if (_busy || !_clock.overdue(now)) return;
    final last = _checkedAt;
    if (last != null && now.difference(last) < const Duration(seconds: 5)) {
      return;
    }
    _busy = true;
    _checkedAt = now;
    try {
      // The server is asked first: with no answer it is this phone that has
      // no internet, and nothing is said about the board.
      final live = await _live
          .get(const GetOptions(source: Source.server))
          .timeout(_answer);
      _uploaded(live.data());
      if (_clock.overdue(DateTime.now())) await _report();
    } catch (error) {
      debugPrint('Board not checked: $error');
    } finally {
      _busy = false;
    }
  }

  Future<void> _report() async {
    final seen = _clock.seen!, demo = _clock.demo;
    final id = offlineAlertId(seen);
    final ref = lab.collection('alerts').doc(id);
    final first = await FirebaseFirestore.instance.runTransaction((tx) async {
      if ((await tx.get(ref)).exists) return false;
      tx.set(ref, {
        'schema': 2,
        'kind': 'offline',
        'category': 'connectivity',
        'title': 'Board offline',
        'stage': 'fault',
        'occurredAt': Timestamp.fromDate(seen),
        'receivedAt': FieldValue.serverTimestamp(),
        'demo': demo,
        'byId': uid,
      });
      return true;
    }, timeout: const Duration(seconds: 15));
    _clock.reported();
    _open.add(id);
    if (!first) return;
    await note('The board is offline');
    // Not waited for: the board may come back meanwhile.
    unawaited(_send(ref, seen, demo));
  }

  Future<void> _send(
    DocumentReference<Map<String, dynamic>> record,
    DateTime seen,
    bool demo,
  ) async {
    try {
      const server = GetOptions(source: Source.server);
      final to =
          (await lab.collection('private').doc('notify').get(server)).data() ??
          {};
      final keys =
          (await lab.collection('private').doc('senders').get(server)).data() ??
          {};
      final settings =
          (await lab.collection('settings').doc('lab').get()).data() ?? {};
      final name = settings['name'];
      final (subject, text) = offlineMessage(
        lab: name is String && name.trim().isNotEmpty
            ? name.trim()
            : 'the laboratory',
        lastSeen: seen,
        demo: demo,
      );
      final sender = MessageSender(MessageKeys.from(keys), _client);
      List<String> list(Object? v) => [
        if (v is List)
          for (final x in v)
            if (x is String && x.isNotEmpty) x,
      ];
      final emails = to['emailOn'] == true ? list(to['emails']) : <String>[];
      final phones = to['whatsappOn'] == true ? list(to['phones']) : <String>[];
      final results = <String, String>{};
      Future<void> channel(String field, Future<String?> Function() go) async {
        String? why;
        for (var i = 0; i < _tries; i++) {
          if (i > 0) await Future<void>.delayed(const Duration(seconds: 10));
          why = await go();
          if (why == null) break;
        }
        results[field] = why == null ? 'accepted' : 'failed';
        if (why != null) results['${field}Why'] = why;
      }

      final waitingFor = [...phones];
      await Future.wait([
        if (emails.isNotEmpty)
          channel('email', () => sender.email(emails, subject, text)),
        if (phones.isNotEmpty)
          channel('whatsapp', () async {
            // Each phone once, whatever happened to the others.
            String? why;
            for (final phone in [...waitingFor]) {
              final problem = await sender.whatsapp(phone, text);
              if (problem == null) {
                waitingFor.remove(phone);
              } else {
                why = problem;
              }
            }
            return why;
          }),
      ]);
      if (results.isNotEmpty) await record.update({'notify': results});
    } catch (error) {
      await note('Offline messages not sent: $error');
    }
  }
}

/// The message services' keys, from `private/senders`. The board writes them
/// there, and only administrators can read them, so they are not in the app.
class MessageKeys {
  const MessageKeys({
    this.emailService = '',
    this.emailTemplate = '',
    this.emailPublic = '',
    this.emailPrivate = '',
    this.whatsappInstance = '',
    this.whatsappToken = '',
  });

  factory MessageKeys.from(Map<String, dynamic> d) {
    String text(String field) => d[field] is String ? d[field] as String : '';
    return MessageKeys(
      emailService: text('emailService'),
      emailTemplate: text('emailTemplate'),
      emailPublic: text('emailPublic'),
      emailPrivate: text('emailPrivate'),
      whatsappInstance: text('whatsappInstance'),
      whatsappToken: text('whatsappToken'),
    );
  }

  final String emailService, emailTemplate, emailPublic, emailPrivate;
  final String whatsappInstance, whatsappToken;
}

/// Sends as the board does: EmailJS for email, UltraMsg for WhatsApp. Each
/// returns null when the service took the message, else why not.
class MessageSender {
  MessageSender(this.keys, this._client);

  final MessageKeys keys;
  final http.Client _client;

  static const _timeout = Duration(seconds: 15);
  static const _noKeys = 'The board has not shared its keys yet.';

  Future<String?> email(List<String> to, String subject, String text) async {
    if (keys.emailService.isEmpty || keys.emailPrivate.isEmpty) return _noKeys;
    return _post(
      Uri.https('api.emailjs.com', '/api/v1.0/email/send'),
      headers: const {'Content-Type': 'application/json'},
      body: jsonEncode({
        'service_id': keys.emailService,
        'template_id': keys.emailTemplate,
        'user_id': keys.emailPublic,
        'accessToken': keys.emailPrivate,
        'template_params': {
          'to_email': to.join(','),
          'subject': subject,
          'message': text,
        },
      }),
    );
  }

  Future<String?> whatsapp(String phone, String text) async {
    // "instance123456" out of whatever was pasted, as on the board.
    final instance = RegExp(r'instance\d+')
        .firstMatch(keys.whatsappInstance)
        ?.group(0);
    if (instance == null || keys.whatsappToken.isEmpty) return _noKeys;
    return _post(
      Uri.https('api.ultramsg.com', '/$instance/messages/chat'),
      body: {'token': keys.whatsappToken, 'to': phone, 'body': text},
      sent: (answer) => RegExp(r'"sent"\s*:\s*"?true').hasMatch(answer),
    );
  }

  Future<String?> _post(
    Uri url, {
    Map<String, String>? headers,
    required Object body,
    bool Function(String answer)? sent,
  }) async {
    try {
      final r = await _client
          .post(url, headers: headers, body: body)
          .timeout(_timeout);
      if (r.statusCode == 200 && (sent?.call(r.body) ?? true)) return null;
      final why = '${r.statusCode} ${r.body.trim()}';
      return why.length > 120 ? why.substring(0, 120) : why;
    } catch (_) {
      return 'No connection'; // never the error itself: it may hold the address
    }
  }
}
