import 'dart:async';
import 'dart:io' show Platform;
import 'dart:ui' show DartPluginRegistrant;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../firebase_options.dart';
import '../logic/lab_time.dart';
import 'offline_watch.dart';

/// Phone notifications for an administrator when someone books the lab or
/// asks to, even while the app is in the background.
///
/// No push server: a small Android service keeps running with a quiet
/// "Laboratory System" notification of its own, listens to the bookings, and shows
/// a notification for each new one. If the phone closes the service (some
/// phones do, to save battery) nothing arrives until the app opens again.
class PhoneAlerts {
  PhoneAlerts._();

  static const _key = 'phoneAlertsOn';
  static const _logKey = 'phoneAlertsLog';

  /// What the watcher last said about itself ("1:35 am  Watching ..."), or
  /// null when it never ran on this phone.
  static Future<String?> lastReport() async {
    if (!supported) return null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    return prefs.getString(_logKey);
  }

  /// Asks the watcher to show a notification now: if one appears, it runs.
  static void sendTest() => FlutterBackgroundService().invoke('test');
  // Ids only, never shown. A phone keeps each channel's sound settings under
  // its id, so they stay as first published.
  static const _watchChannel = 'smartlab_watch';
  static const _bookingChannel = 'smartlab_bookings';
  static const _alarmChannel = 'smartlab_alarms';
  static const _serviceNoteId = 7001;

  /// Only the Android app can keep a service running.
  static bool get supported => !kIsWeb && Platform.isAndroid;

  /// Called once when the app starts: gets the service ready, and starts it
  /// again if this phone had it on.
  static Future<void> setUp() async {
    if (!supported) return;
    try {
      final android = FlutterLocalNotificationsPlugin()
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      await android?.createNotificationChannel(
        const AndroidNotificationChannel(
          _watchChannel,
          'Laboratory System running',
          description: 'Shown while this phone watches for new bookings.',
          importance: Importance.low,
        ),
      );
      await android?.createNotificationChannel(
        const AndroidNotificationChannel(
          _alarmChannel,
          'Alarms',
          description: 'Gas or heat in the lab.',
          importance: Importance.max,
        ),
      );
      await android?.createNotificationChannel(
        const AndroidNotificationChannel(
          _bookingChannel,
          'New bookings and problems',
          description:
              'Someone booked the lab, asked to, or reported a problem.',
          importance: Importance.high,
        ),
      );
      await FlutterBackgroundService().configure(
        androidConfiguration: AndroidConfiguration(
          onStart: phoneAlertsStart,
          autoStart: false,
          autoStartOnBoot: true,
          isForegroundMode: true,
          notificationChannelId: _watchChannel,
          initialNotificationTitle: 'Laboratory System',
          initialNotificationContent: 'Watching for bookings and problems',
          foregroundServiceNotificationId: _serviceNoteId,
          foregroundServiceTypes: [AndroidForegroundType.remoteMessaging],
        ),
        iosConfiguration: IosConfiguration(autoStart: false),
      );
      if (await isOn() && !await FlutterBackgroundService().isRunning()) {
        await FlutterBackgroundService().startService();
      }
    } catch (error) {
      debugPrint('Phone notifications not set up: $error');
    }
  }

  /// Whether this phone was set to get them.
  static Future<bool> isOn() async {
    if (!supported) return false;
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_key) ?? false;
  }

  /// Asks Android for permission to notify, then starts watching. Returns
  /// why it could not, or null.
  static Future<String?> turnOn() async {
    if (!supported) return 'Only the Android app can do this.';
    final android = FlutterLocalNotificationsPlugin()
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    final allowed = await android?.requestNotificationsPermission() ?? true;
    if (!allowed) {
      return 'Notifications are off for Laboratory System. Allow them in the phone '
          'settings, then try again.';
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_key, true);
    final service = FlutterBackgroundService();
    if (!await service.isRunning()) await service.startService();
    return null;
  }

  static const _battery = MethodChannel('laboratory/battery');

  /// Whether the watcher is running now.
  static Future<bool> isRunning() async {
    if (!supported) return false;
    try {
      return await FlutterBackgroundService().isRunning();
    } catch (_) {
      return false;
    }
  }

  /// Whether Android leaves the app alone when the screen is off.
  static Future<bool> isUnrestricted() async {
    if (!supported) return true;
    try {
      return await _battery.invokeMethod<bool>('isUnrestricted') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Android's own question: let Laboratory System run in the background.
  static Future<void> askUnrestricted() async {
    try {
      await _battery.invokeMethod<bool>('askUnrestricted');
    } catch (_) {
      await openAppSettings();
    }
  }

  /// The app's page in the phone settings (battery, auto-launch).
  static Future<void> openAppSettings() async {
    try {
      await _battery.invokeMethod<bool>('openAppSettings');
    } catch (error) {
      debugPrint('Settings not opened: $error');
    }
  }

  static Future<void> turnOff() async {
    if (!supported) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_key, false);
    FlutterBackgroundService().invoke('stop');
  }
}

/// What a notification says for a new booking or request, from its
/// document: ("New booking", "Sam Student · Tue 3 Dec, 2:00 pm to 4:00 pm ·
/// Project work").
(String, String) bookingNotice(
  Map<String, dynamic> d, {
  required bool request,
}) {
  final who = d['byName'] is String ? d['byName'] as String : 'Someone';
  final parts = [who, ?_when(d['date'], d['start'], d['end'])];
  final purpose = d['purpose'];
  if (purpose is String && purpose.trim().isNotEmpty) parts.add(purpose.trim());
  return (
    request ? 'Booking request waiting for you' : 'New booking',
    parts.join(' · '),
  );
}

/// Runs inside the background service, apart from the app's screens. Each
/// step is noted for the Notifications page, so a phone where it stops can
/// say where.
@pragma('vm:entry-point')
Future<void> phoneAlertsStart(ServiceInstance service) async {
  DartPluginRegistrant.ensureInitialized();
  service.on('stop').listen((_) => service.stopSelf());
  final prefs = await SharedPreferences.getInstance();

  String clock() {
    final t = DateTime.now();
    return '${t.hour}:${t.minute.toString().padLeft(2, '0')}';
  }

  Future<void> note(String what) async {
    try {
      await prefs.setString(PhoneAlerts._logKey, '${clock()}  $what');
    } catch (_) {}
  }

  void tell(String content) {
    if (service is AndroidServiceInstance) {
      service.setForegroundNotificationInfo(
        title: 'Laboratory System',
        content: content,
      );
    }
  }

  try {
    await prefs.reload();
    if (prefs.getBool(PhoneAlerts._key) != true) {
      await note('Stopped: turned off on this phone');
      await service.stopSelf();
      return;
    }
    await note('Starting');

    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
    final user = await FirebaseAuth.instance.authStateChanges().first;
    if (user == null) {
      await note('Stopped: nobody signed in');
      await service.stopSelf();
      return;
    }
    final db = FirebaseFirestore.instance;
    Map<String, dynamic>? profile;
    try {
      profile = (await db.doc('users/${user.uid}').get()).data();
    } catch (error) {
      await note('Could not read the profile: $error');
    }
    // Everyone hears about alarms and their own bookings; administrators
    // also about everyone's bookings; administrators and technicians about
    // reported problems.
    final role = profile?['role'];
    final admin = role == 'administrator';
    final student = role == 'student';
    // Who repairs: hears about every problem someone reports.
    final fixer = admin || role == 'technician';
    if (!const [
      'administrator',
      'technician',
      'viewer',
      'student',
    ].contains(role)) {
      await note('Stopped: this account gets no phone notifications');
      await service.stopSelf();
      return;
    }
    FirebaseAuth.instance.authStateChanges().listen((u) async {
      if (u != null) return;
      await note('Stopped: signed out');
      await service.stopSelf();
    });

    final notes = FlutterLocalNotificationsPlugin();
    await notes.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ),
    );
    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        PhoneAlerts._bookingChannel,
        'New bookings and problems',
        importance: Importance.high,
        priority: Priority.high,
      ),
    );
    var nextId = 1;
    void show(String title, String body, NotificationDetails how) {
      notes.show(
        id: nextId++,
        title: title,
        body: body,
        notificationDetails: how,
      );
    }

    // The test from the Notifications page.
    service.on('test').listen((_) async {
      show('Laboratory System test', 'The background watcher works.', details);
      await note('Test notification sent');
    });

    final since = Timestamp.now();
    final lab = db.doc('labs/lab-b03');
    void failed(String what, Object e) => note('$what not watched: $e');

    // A Medium alarm to technicians, a High one to everybody, each once.
    const alarmDetails = NotificationDetails(
      android: AndroidNotificationDetails(
        PhoneAlerts._alarmChannel,
        'Alarms',
        importance: Importance.max,
        priority: Priority.max,
        category: AndroidNotificationCategory.alarm,
      ),
    );
    final told = <String>{};
    lab
        .collection('alerts')
        .where('receivedAt', isGreaterThan: since)
        .snapshots()
        .listen((snapshot) {
          for (final change in snapshot.docChanges) {
            if (change.type == DocumentChangeType.removed) continue;
            final d = change.doc.data();
            if (d == null) continue;
            final level = alarmToTell(d, role: role);
            if (level == null) continue;
            final key = '${change.doc.id}:$level';
            if (told.contains(key)) continue;
            told.add(key);
            final (title, body) = level == 'offline' || level == 'online'
                ? boardNotice(d, student: student)
                : alarmNotice(d, student: student);
            show(title, body, alarmDetails);
            note('Alarm notified: $title');
          }
        }, onError: (Object e) => failed('Alarms', e));

    // Their own bookings: cancelled by someone else.
    final cancels = <String, int>{};
    var bookingsKnown = false;
    lab
        .collection('bookingRecords')
        .where('byId', isEqualTo: user.uid)
        .snapshots()
        .listen((snapshot) {
          for (final doc in snapshot.docs) {
            final d = doc.data();
            final count = cancelledByOthers(d);
            final before = cancels[doc.id];
            cancels[doc.id] = count;
            // The first look only learns what is there already.
            if (!bookingsKnown || before == null || count <= before) continue;
            final (title, body) = cancelNotice(d);
            show(title, body, details);
            note('Notified: $title');
          }
          bookingsKnown = true;
        }, onError: (Object e) => failed('Your bookings', e));

    // Their own requests: approved or declined, or the time came with no
    // answer (then it was not booked).
    final requests = <String, String>{};
    final stillWaiting = <String, Map<String, dynamic>>{};
    final lapsedTold = <String>{};
    lab
        .collection('bookingRequests')
        .where('byId', isEqualTo: user.uid)
        .snapshots()
        .listen((snapshot) {
          for (final doc in snapshot.docs) {
            final d = doc.data();
            final status = '${d['status']}';
            final before = requests[doc.id];
            requests[doc.id] = status;
            if (status == 'waiting') {
              stillWaiting[doc.id] = d;
            } else {
              stillWaiting.remove(doc.id);
            }
            if (before != 'waiting' || status == 'waiting') continue;
            final (title, body) = answerNotice(d);
            show(title, body, details);
            note('Notified: $title');
          }
        }, onError: (Object e) => failed('Your requests', e));
    // Once a minute: a request whose time has started since the watcher
    // began, still with no answer.
    final began = DateTime.now();
    Timer.periodic(const Duration(minutes: 1), (_) {
      final now = DateTime.now();
      for (final MapEntry(key: id, value: d) in stillWaiting.entries) {
        final starts = requestStart(d);
        if (starts == null || lapsedTold.contains(id)) continue;
        if (starts.isAfter(now) || starts.isBefore(began)) continue;
        lapsedTold.add(id);
        final (title, body) = lapsedNotice(d);
        show(title, body, details);
        note('Notified: $title');
      }
    });

    // Everything added to [collection] from now on that [notice] has words for.
    void watchNew(
      String collection,
      String name,
      (String, String)? Function(Map<String, dynamic> d) notice,
    ) {
      lab
          .collection(collection)
          .where('createdAt', isGreaterThan: since)
          .snapshots()
          .listen((snapshot) {
            for (final change in snapshot.docChanges) {
              if (change.type != DocumentChangeType.added) continue;
              final d = change.doc.data();
              // Nobody is told of what they did themselves.
              if (d == null || d['byId'] == user.uid) continue;
              if (notice(d) case (final title, final body)) {
                show(title, body, details);
                note('Notified: $title');
              }
            }
          }, onError: (Object e) => failed(name, e));
    }

    if (admin) {
      // The board cannot say itself that it lost its power or Wi-Fi.
      unawaited(OfflineWatch(lab: lab, uid: user.uid, note: note).start());
      watchNew(
        'bookingRecords',
        'Bookings',
        (d) => bookingNotice(d, request: false),
      );
      watchNew(
        'bookingRequests',
        'Bookings',
        (d) => bookingNotice(d, request: true),
      );
    }
    if (fixer) {
      // Problems people report (the board's own sensor records are left
      // out: those come and go by themselves).
      watchNew(
        'health',
        'Problems',
        (d) => d['source'] == 'user' ? problemNotice(d) : null,
      );
    }

    final what = admin
        ? 'alarms, bookings and problems'
        : fixer
        ? 'alarms, problems and your bookings'
        : 'alarms and your bookings';
    await note('Watching for $what');
    tell('Watching for $what');
    // A sign of life every 5 minutes: shows when the phone last let it run.
    Timer.periodic(const Duration(minutes: 5), (_) async {
      await note('Watching for $what');
      tell('Watching for $what · checked ${clock()}');
    });
  } catch (error) {
    await note('Stopped by an error: $error');
    await service.stopSelf();
  }
}

/// What a notification says for a problem someone reported.
(String, String) problemNotice(Map<String, dynamic> d) {
  String text(Object? v) => v is String ? v.trim() : '';
  final where = text(d['location']);
  final note = text(d['note']);
  final who = text(d['byName']);
  return (
    'Problem reported${where.isEmpty ? '' : ': $where'}',
    [if (note.isNotEmpty) note, if (who.isNotEmpty) 'by $who'].join(' · '),
  );
}

/// How many cancellations of this booking someone else made.
int cancelledByOthers(Map<String, dynamic> d) {
  final changes = d['changes'];
  if (changes is! List) return 0;
  return changes
      .where(
        (c) =>
            c is Map && c['kind'] == 'cancelled' && c['byName'] != d['byName'],
      )
      .length;
}

/// "Mon 3 Aug, 9:00 to 11:00": as much of it as is known, else null.
String? _when(Object? date, Object? start, Object? end) {
  final day = date is String ? DateTime.tryParse('${date}T00:00:00Z') : null;
  final parts = [
    if (day != null)
      '${LabTime.weekdayShort[day.weekday - 1]} ${day.day} '
          '${LabTime.months[day.month - 1]}',
    if (start is int && end is int)
      '${LabTime.clock(start)} to ${LabTime.clock(end)}',
  ];
  return parts.isEmpty ? null : parts.join(', ');
}

/// What a notification says when someone else cancelled your booking.
(String, String) cancelNotice(Map<String, dynamic> d) {
  final changes = d['changes'];
  Map<dynamic, dynamic>? last;
  if (changes is List) {
    for (final c in changes) {
      if (c is Map && c['kind'] == 'cancelled') last = c;
    }
  }
  final reason = last?['reason'];
  return (
    'Your booking was cancelled',
    [
      ?_when(d['date'], last?['start'], last?['end']),
      if (d['purpose'] is String && (d['purpose'] as String).isNotEmpty)
        d['purpose'] as String,
      if (reason is String && reason.trim().isNotEmpty)
        'Reason: ${reason.trim()}',
    ].join(' · '),
  );
}

/// What a notification says when a request was answered.
(String, String) answerNotice(Map<String, dynamic> d) {
  final approved = d['status'] == 'approved';
  return (
    approved ? 'Booking request approved' : 'Booking request declined',
    _when(d['date'], d['start'], d['end']) ?? '',
  );
}

/// When a request's time starts, from its date and start minute.
DateTime? requestStart(Map<String, dynamic> d) {
  final date = d['date'], start = d['start'];
  if (date is! String || start is! int) return null;
  try {
    return LabTime.moment(date, start);
  } on FormatException {
    return null;
  }
}

/// What a notification says when a request's time came with no answer.
(String, String) lapsedNotice(Map<String, dynamic> d) => (
  'Booking request not answered',
  [
    ?_when(d['date'], d['start'], d['end']),
    'Not approved in time, so it was not booked.',
  ].join(' · '),
);

/// Which level of an alarm this person should hear about now: "high"
/// (everybody), "medium" (technicians only), or null. Low is never told.
/// A board from before the three levels gave no level: its alarms were for
/// everybody.
///
/// The board going offline, and coming back, is for everybody too: "offline"
/// and "online".
String? alarmToTell(Map<String, dynamic> d, {required Object? role}) {
  if (d['kind'] == 'offline') {
    return switch (d['stage']) {
      'fault' => 'offline',
      'recovered' => 'online',
      _ => null,
    };
  }
  if (d['category'] != 'safety' && d['category'] != 'temperature') return null;
  if (d['stage'] != 'confirmed' && d['stage'] != 'clear') return null;
  final level = d['level'] ?? 'high';
  if (level == 'high') return 'high';
  if (level == 'medium' && role == 'technician') return 'medium';
  return null;
}

/// What a notification says when the board went offline or came back.
(String, String) boardNotice(Map<String, dynamic> d, {bool student = false}) {
  final demo = d['demo'] == true ? 'Demo: ' : '';
  if (d['stage'] == 'recovered') {
    return ('${demo}Board back online', 'The lab is being watched again.');
  }
  return (
    '${demo}Board offline',
    student
        ? 'The app cannot show if the lab is safe until it is back.'
        : 'Gas and heat alarms cannot be sent until it is back. Check its '
              'power and Wi-Fi.',
  );
}

/// What an alarm notification says. Students are told to keep out.
(String, String) alarmNotice(Map<String, dynamic> d, {bool student = false}) {
  final title = d['title'] is String && (d['title'] as String).trim().isNotEmpty
      ? (d['title'] as String).trim()
      : 'Alarm in the lab';
  final level = switch (d['level']) {
    'medium' => 'Medium: ',
    'high' => 'High: ',
    _ => '',
  };
  return (
    '${d['demo'] == true ? 'Demo: ' : ''}$level$title',
    student
        ? 'Stay out of the lab and tell staff. If you see fire, call 999.'
        : d['level'] == 'medium'
        ? 'Open Laboratory System and check the room on the camera or in person, then '
              'decide. If you see fire, get out and call 999.'
        : 'Open Laboratory System. A technician must check the room; if you see '
              'fire, get out and call 999.',
  );
}
