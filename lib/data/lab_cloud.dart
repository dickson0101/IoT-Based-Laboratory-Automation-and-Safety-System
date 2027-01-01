import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import '../logic/lab_time.dart';
import '../models/booking.dart';
import '../models/lab_models.dart';
import '../models/lab_records.dart';
import '../models/lab_status.dart';
import '../models/semester.dart';
import '../state/lab_state.dart';
import 'lab_backend.dart';

DateTime? _date(Object? value) => value is Timestamp ? value.toDate() : null;

String? _text(Object? value) => value is String ? value : null;

int? _int(Object? value) => value is num ? value.toInt() : null;

/// The app's only link to Firestore; the shapes are in docs/data-contract.md.
///
/// Nothing is listened to until the signed-in account's profile has loaded,
/// and nothing is written unless somebody tapped. Writes are transactions:
/// those fail without a connection instead of being queued and arriving
/// later, when a request to switch something may no longer be wanted.
class LabCloud implements LabBackend {
  LabCloud(this._state, {this.labId = 'lab-b03'});

  final LabState _state;
  final String labId;

  static const _retry = Duration(seconds: 15);
  static const _writeTimeout = Duration(seconds: 12);

  FirebaseFirestore get _db => FirebaseFirestore.instance;
  DocumentReference<Map<String, dynamic>> get _lab => _db.doc('labs/$labId');

  String? _uid;
  UserRole? _role;

  /// Grows at every stop, so a late callback or retry from the last
  /// sign-in does nothing.
  int _session = 0;

  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _profile;
  final Map<String, StreamSubscription<Object?>> _listeners = {};
  final List<Timer> _retries = [];

  // --- Signing in and out ---------------------------------------------------

  void start(String uid) {
    if (_uid == uid) return;
    stop();
    _uid = uid;
    _listenToProfile(uid);
  }

  void stop() {
    _session++;
    _profile?.cancel();
    _profile = null;
    _stopData();
    _uid = null;
    _state.clear();
  }

  void _stopData() {
    for (final listener in _listeners.values) {
      listener.cancel();
    }
    _listeners.clear();
    for (final timer in _retries) {
      timer.cancel();
    }
    _retries.clear();
    _role = null;
  }

  void _listenToProfile(String uid) {
    final session = _session;
    _profile?.cancel();
    _profile = _db
        .doc('users/$uid')
        .snapshots()
        .listen(
          (snapshot) {
            if (session != _session) return;
            _state.setLoadFailed('profile', failed: false);
            final data = snapshot.data();
            if (data == null) {
              // An empty cache does not mean the account has no profile.
              if (snapshot.metadata.isFromCache) return;
              _stopData();
              _state.applyAccount(AccountState.noProfile);
              return;
            }
            final user = _user(uid, data);
            if (user == null) {
              _stopData();
              _state.applyAccount(AccountState.unknownRole);
              return;
            }
            final changed = _role != user.role;
            // What the old role could see must not stay for the new one.
            if (changed && _role != null) _state.clear();
            _state.applyAccount(AccountState.ready, user);
            _syncSignInEmail(uid, user);
            if (changed) {
              _stopData();
              _role = user.role;
              _listenToData(user.role);
            }
          },
          onError: (Object error) {
            if (session != _session) return;
            debugPrint('Profile not loaded: $error');
            _state.setLoadFailed('profile', failed: true);
            _retries.add(
              Timer(_retry, () {
                if (session == _session) _listenToProfile(uid);
              }),
            );
          },
        );
  }

  /// A list that may be empty. The phone remembers an empty one, and gives it
  /// first as "from the cache". When the internet then says it really is
  /// empty, only that mark changes, and without [includeMetadataChanges] the
  /// app is never told: the schedule stayed on "Loading".
  static Stream<QuerySnapshot<Map<String, dynamic>>> _live(
    Query<Map<String, dynamic>> query,
  ) => query.snapshots(includeMetadataChanges: true);

  void _listen<T>(
    String name,
    Stream<T> Function() open,
    void Function(T value) apply,
  ) {
    final session = _session;
    _listeners[name]?.cancel();
    void failed(Object error) {
      if (session != _session) return;
      debugPrint('$name not loaded: $error');
      _state.setLoadFailed(name, failed: true);
      _retries.add(
        Timer(_retry, () {
          if (session == _session) _listen(name, open, apply);
        }),
      );
    }

    _listeners[name] = open().listen((value) {
      if (session != _session) return;
      try {
        apply(value);
        _state.setLoadFailed(name, failed: false);
      } catch (error) {
        // A damaged document must not take the other listeners down.
        debugPrint('$name unreadable: $error');
        _state.setLoadFailed(name, failed: true);
      }
    }, onError: failed);
  }

  void _listenToData(UserRole role) {
    _listen('status', () => _lab.collection('status').doc('live').snapshots(), (
      snapshot,
    ) {
      final data = snapshot.data();
      if (data != null) {
        _state.applyStatus(
          LabStatus.fromMap(data, toDate: _date),
          fromCache: snapshot.metadata.isFromCache,
        );
      } else if (!snapshot.metadata.isFromCache) {
        _state.applyNoStatus();
      }
    });

    // Students do not see the camera (the rules agree).
    if (role != UserRole.student) {
      _listen(
        'camera',
        () => _lab.collection('camera').doc('latest').snapshots(),
        (snapshot) {
          final jpeg = snapshot.data()?['jpeg'];
          _state.applyPhoto(
            jpeg is Blob
                ? CameraPhoto(
                    bytes: jpeg.bytes,
                    takenAt: _date(snapshot.data()?['capturedAt']),
                  )
                : null,
          );
        },
      );
    }

    _listen('devices', () => _live(_lab.collection('devices')), (snapshot) {
      // An empty cache is not an empty lab.
      if (snapshot.docs.isEmpty && snapshot.metadata.isFromCache) return;
      _state.applyDevices([
        for (final doc in snapshot.docs) ?_device(doc.id, doc.data()),
      ]);
    });

    _listen(
      'settings',
      () => _lab.collection('settings').doc('lab').snapshots(),
      (snapshot) => _state.applySettings(_settings(snapshot.data())),
    );

    _listen('semesters', () => _live(_lab.collection('semesters')), (snapshot) {
      if (snapshot.docs.isEmpty && snapshot.metadata.isFromCache) return;
      final list = [
        for (final doc in snapshot.docs) ?_semester(doc.id, doc.data()),
      ];
      _state.applySemesters(list);
      if (list.isEmpty && role.isAdmin) _moveOldTimetable();
    });

    _listen(
      'holidays',
      () => _lab.collection('holidays').snapshots(),
      (snapshot) => _state.applyHolidays([
        for (final doc in snapshot.docs)
          if (_text(doc.data()['from']) case final from?)
            if (_text(doc.data()['to']) case final to?)
              Holiday(
                id: doc.id,
                name: _text(doc.data()['name']) ?? 'Closed',
                from: from,
                to: to,
              ),
      ]),
    );

    // From the start of this week, so the days already shown are complete.
    final today = LabTime.day(_state.labNow);
    final from = LabTime.key(today.subtract(const Duration(days: 7)));

    // Only the cancellation documents have a date; the week has none.
    _listen(
      'cancelled classes',
      () => _lab
          .collection('timetable')
          .where('date', isGreaterThanOrEqualTo: from)
          .snapshots(),
      (snapshot) {
        final all = <String, Map<String, String>>{};
        for (final doc in snapshot.docs) {
          final date = _text(doc.data()['date']);
          final classes = doc.data()['classes'];
          if (date == null || classes is! Map) continue;
          all[date] = {
            for (final e in classes.entries)
              if (e.key is String && e.value is Map)
                e.key as String: _text((e.value as Map)['reason']) ?? '',
          };
        }
        _state.applyCancellations(all);
      },
    );
    _listen(
      'bookings',
      () => _live(
        _lab.collection('bookings').where('date', isGreaterThanOrEqualTo: from),
      ),
      (snapshot) {
        if (snapshot.docs.isEmpty && snapshot.metadata.isFromCache) return;
        _state.applyBookings(
          Booking.group([
            for (final doc in snapshot.docs) ?_bookingPart(doc.data()),
          ]),
        );
      },
    );

    _listen(
      'health',
      () => _lab
          .collection('health')
          .orderBy('createdAt', descending: true)
          .limit(30)
          .snapshots(),
      (snapshot) => _state.applyHealth([
        for (final doc in snapshot.docs) _health(doc.id, doc.data()),
      ]),
    );

    _listenToAlerts(role);
    _listenToBookingRequests(role, LabTime.key(today));
    // A 30-day no-show window plus the 14 days it then lasts, with room.
    _listenToBookingHistory(
      role,
      LabTime.key(today.subtract(const Duration(days: 46))),
    );

    // Everybody's profile photo: small, and only for people signed in.
    _listen('photos', () => _db.collection('avatars').snapshots(), (snapshot) {
      _state.applyAvatars({
        for (final doc in snapshot.docs)
          if (doc.data()['jpeg'] case final Blob jpeg) doc.id: jpeg.bytes,
      });
    });

    if (!role.isStaff) return;

    _listen('people', () => _db.collection('users').snapshots(), (snapshot) {
      _state.applyUsers([
        for (final doc in snapshot.docs) ?_user(doc.id, doc.data()),
      ]);
    });
  }

  void _listenToBookingRequests(UserRole role, String today) {
    final all = _lab.collection('bookingRequests');
    // The rules let only an administrator list everybody's.
    final query = role.isAdmin
        ? all.where('date', isGreaterThanOrEqualTo: today)
        : all.where('byId', isEqualTo: _uid);
    _listen(
      'booking requests',
      () => query.snapshots(),
      (snapshot) => _state.applyBookingRequests([
        for (final doc in snapshot.docs) ?_bookingRequest(doc.id, doc.data()),
      ]),
    );
  }

  void _listenToBookingHistory(UserRole role, String since) {
    final all = _lab.collection('bookingRecords');
    final query = role.isStaff
        ? all.where('date', isGreaterThanOrEqualTo: since)
        : all.where('byId', isEqualTo: _uid);
    _listen(
      'booking records',
      () => query.snapshots(),
      (snapshot) => _state.applyBookingRecords([
        for (final doc in snapshot.docs) ?_bookingRecord(doc.id, doc.data()),
      ]),
    );
  }

  List<AlertItem> _events = const [];
  List<AlertItem> _oldRecords = const [];

  void _listenToAlerts(UserRole role) {
    _events = const [];
    _oldRecords = const [];
    void publish() => _state.applyAlerts([..._events, ..._oldRecords]);
    // Administrators and staff see the whole history; students the latest.
    final all = role != UserRole.student;

    _listen(
      'alerts',
      () => _lab
          .collection('alerts')
          .orderBy('occurredAt', descending: true)
          .limit(all ? 50 : 5)
          .snapshots(),
      (snapshot) {
        _events = [
          for (final doc in snapshot.docs) ?_alert(doc.id, doc.data()),
        ];
        publish();
      },
    );
    if (!all) return;
    // Records from before v2.1 have createdAt instead of occurredAt.
    _listen(
      'old alerts',
      () => _lab
          .collection('alerts')
          .orderBy('createdAt', descending: true)
          .limit(20)
          .snapshots(),
      (snapshot) {
        _oldRecords = [
          for (final doc in snapshot.docs)
            if (doc.data()['schema'] != 2) ?_alert(doc.id, doc.data()),
        ];
        publish();
      },
    );
  }

  // --- Reading documents ----------------------------------------------------

  static LabUser? _user(String id, Map<String, dynamic> d) {
    final role = UserRole.parse(d['role']);
    if (role == null) return null; // the board, or a role this app cannot read
    return LabUser(
      id: id,
      name: _text(d['name']) ?? 'Unnamed',
      email: _text(d['email']) ?? '',
      role: role,
      phone: _text(d['phone']) ?? '',
      seenNotices: {
        if (d['seenNotices'] case final List<dynamic> seen)
          for (final key in seen)
            if (key is String) key,
      },
    );
  }

  static EquipmentItem? _device(String id, Map<String, dynamic> d) {
    final slot = _int(d['slot']);
    if (slot == null || !outputSlots.containsKey(slot)) return null;
    return EquipmentItem(
      id: id,
      name: _text(d['name']) ?? 'Device',
      kind: DeviceKind.values.asNameMap()[d['kind']] ?? DeviceKind.light,
      slot: slot,
      zone: _text(d['zone']) ?? '',
    );
  }

  static LabSettings _settings(Map<String, dynamic>? d) {
    const fallback = LabSettings();
    if (d == null) return fallback;
    return LabSettings(
      name: _text(d['name']) ?? '',
      building: _text(d['building']) ?? '',
      roomNumber: _text(d['roomNumber']) ?? '',
      vacancyMinutes: _int(d['vacancyMinutes']) ?? fallback.vacancyMinutes,
      preparationMinutes:
          _int(d['preparationMinutes']) ?? fallback.preparationMinutes,
      openFromMinute: _int(d['openFromMinute']) ?? fallback.openFromMinute,
      openToMinute: _int(d['openToMinute']) ?? fallback.openToMinute,
      semesterFrom: _text(d['semesterFrom']),
      semesterTo: _text(d['semesterTo']),
      closedWeekdays: {
        if (d['closedWeekdays'] case final List<dynamic> days)
          for (final day in days)
            if (day is int && day >= 0 && day <= 6) day,
      },
      bookingLimitMinutes:
          _int(d['bookingLimitMinutes']) ?? fallback.bookingLimitMinutes,
      bookAheadDays: switch (_int(d['bookAheadDays'])) {
        final int days when days >= 1 && days <= 30 => days,
        _ => fallback.bookAheadDays,
      },
      // Shown as the board will use it: kept within its limits.
      smokeAlarmMv: (_int(d['smokeAlarmMv']) ?? fallback.smokeAlarmMv).clamp(
        LabSettings.smokeAlarmMinMv,
        LabSettings.smokeAlarmMaxMv,
      ),
      heatAlarmC: (_int(d['heatAlarmC']) ?? fallback.heatAlarmC).clamp(
        LabSettings.heatAlarmMinC,
        LabSettings.heatAlarmMaxC,
      ),
      gasRiseMv: (_int(d['gasRiseMv']) ?? fallback.gasRiseMv).clamp(
        LabSettings.gasRiseMinMv,
        LabSettings.gasRiseMaxMv,
      ),
    );
  }

  static Semester? _semester(String id, Map<String, dynamic> d) {
    final from = _text(d['from']);
    final to = _text(d['to']);
    if (from == null || to == null) return null;
    return Semester(
      id: id,
      name: _text(d['name']) ?? 'Semester',
      from: from,
      to: to,
      week: _week(d),
    );
  }

  static Map<int, List<ScheduleEntry>> _week(Map<String, dynamic>? d) {
    final raw = d?['entries'];
    final week = <int, List<ScheduleEntry>>{};
    if (raw is! List) return week;
    for (final (index, item) in raw.indexed) {
      if (item is! Map) continue;
      final day = _int(item['day']);
      final start = _text(item['start']);
      final end = _text(item['end']);
      if (day == null || day < 0 || day > 6 || start == null || end == null) {
        continue;
      }
      (week[day] ??= []).add(
        ScheduleEntry(
          id: _text(item['id']) ?? 'sch-$index',
          subject: _text(item['subject']) ?? '',
          startTime: start,
          endTime: end,
          lecturer: _text(item['lecturer']) ?? '',
          room: _text(item['room']) ?? '',
          group: _text(item['group']),
          enrolled: _int(item['enrolled']),
          code: _text(item['code']),
          weeks: WeekPattern.parse(_text(item['weeks'])),
        ),
      );
    }
    return week;
  }

  static BookingPart? _bookingPart(Map<String, dynamic> d) {
    final date = _text(d['date']);
    final slot = _int(d['slot']);
    final id = _text(d['bookingId']);
    if (date == null || slot == null || id == null) return null;
    return BookingPart(
      date: date,
      slot: slot,
      bookingId: id,
      purpose: _text(d['purpose']) ?? '',
      byId: _text(d['byId']) ?? '',
      byName: _text(d['byName']) ?? '',
    );
  }

  /// The booking a request or a record holds, or null when it makes no sense.
  static Booking? _booking(String id, Map<String, dynamic> d) {
    final date = _text(d['date']);
    final start = _int(d['start']);
    final end = _int(d['end']);
    final byId = _text(d['byId']);
    if (date == null || DateTime.tryParse(date) == null) return null;
    if (start == null || end == null || byId == null) return null;
    if (start < 0 || end > 24 * 60 || end <= start) return null;
    return Booking(
      id: id,
      date: date,
      startMinute: start,
      endMinute: end,
      purpose: _text(d['purpose']) ?? '',
      byId: byId,
      byName: _text(d['byName']) ?? '',
    );
  }

  static BookingRequest? _bookingRequest(String id, Map<String, dynamic> d) {
    final booking = _booking(id, d);
    final state = RequestState.values.asNameMap()[d['status']];
    if (booking == null || state == null) return null;
    return BookingRequest(
      state: state,
      // The rules make this the server's time, and nobody can change it.
      requestedAt: _date(d['createdAt']),
      booking: booking,
    );
  }

  static BookingRecord? _bookingRecord(String id, Map<String, dynamic> d) {
    final booking = _booking(id, d);
    if (booking == null) return null;
    return BookingRecord(
      excusedBy: _text(d['excusedBy']),
      changes: [
        if (d['changes'] case final List<dynamic> list)
          for (final item in list) ?_change(item),
      ],
      booking: booking,
    );
  }

  /// A booking as it is stored; [_booking] reads it back.
  static Map<String, Object> _bookingFields(Booking booking) => {
    'date': booking.date,
    'start': booking.startMinute,
    'end': booking.endMinute,
    'purpose': booking.purpose,
    'byId': booking.byId,
    'byName': booking.byName,
  };

  static BookingChange? _change(Object? raw) {
    if (raw is! Map) return null;
    final kind = ChangeKind.values.asNameMap()[raw['kind']];
    final start = _int(raw['start']);
    final end = _int(raw['end']);
    if (kind == null || start == null || end == null) return null;
    if (start < 0 || end > 24 * 60) return null;
    return BookingChange(
      kind: kind,
      start: start,
      end: end,
      byName: _text(raw['byName']) ?? '',
      reason: _text(raw['reason']) ?? '',
      toName: _text(raw['toName']) ?? '',
    );
  }

  static HealthItem _health(String id, Map<String, dynamic> d) => HealthItem(
    id: id,
    fromBoard: d['source'] == 'system',
    location: _text(d['location']) ?? '',
    note: _text(d['note']) ?? '',
    open: d['status'] != 'fixed',
    // Null only for the moment before the server fills in its time.
    createdAt: _date(d['createdAt']) ?? DateTime.now(),
    byName: _text(d['byName']),
    fixedBy: _text(d['fixedBy']),
    hasPhoto: d['hasPhoto'] == true,
    fixNote: _text(d['fixNote']),
    hasFixPhoto: d['hasFixPhoto'] == true,
  );

  static AlertItem? _alert(String id, Map<String, dynamic> d) {
    final legacy = d['schema'] != 2;
    final at = _date(legacy ? d['createdAt'] : d['occurredAt']);
    final stage = legacy
        ? AlertStage.legacy
        : AlertStage.values.asNameMap()[d['stage']];
    if (at == null || stage == null) return null;
    final temperature = d['temperatureC'];
    return AlertItem(
      id: id,
      title: _text(d['title']) ?? 'Alert',
      category:
          AlertCategory.values.asNameMap()[d['category']] ??
          AlertCategory.safety,
      stage: stage,
      occurredAt: at,
      receivedAt: _date(d['receivedAt']),
      confirmedAt: _date(d['confirmedAt']),
      clearedAt: _date(d['clearedAt']),
      closedAt: _date(d['closedAt']),
      smokeMilliVolts: _int(d['smokeMilliVolts']),
      temperatureC: temperature is num ? temperature.toDouble() : null,
      outcome: CheckOutcome.fromCode(d['outcome']),
      checkedBy: _text(d['checkedBy']),
      checkedHow: _text(d['checkedHow']),
      level: GasLevel.values.asNameMap()[d['level']],
      raisedBy: _text(d['raisedBy']),
      acknowledged: d['acknowledged'] == true,
      acknowledgedBy: _text(d['acknowledgedBy']),
      acknowledgedAt: _date(d['acknowledgedAt']),
      report: _text(d['report']),
      demo: d['demo'] == true,
      emailResult: switch (d['notify']) {
        final Map<String, dynamic> n => _text(n['email']),
        _ => null,
      },
      whatsappResult: switch (d['notify']) {
        final Map<String, dynamic> n => _text(n['whatsapp']),
        _ => null,
      },
      emailWhy: switch (d['notify']) {
        final Map<String, dynamic> n => _text(n['emailWhy']),
        _ => null,
      },
      whatsappWhy: switch (d['notify']) {
        final Map<String, dynamic> n => _text(n['whatsappWhy']),
        _ => null,
      },
    );
  }

  // --- Writing --------------------------------------------------------------

  Future<void> _commit(Future<void> Function(Transaction tx) body) async {
    try {
      await _db
          .runTransaction<void>(body, timeout: _writeTimeout, maxAttempts: 3)
          .timeout(_writeTimeout);
    } on SaveFailure {
      rethrow;
    } on TimeoutException {
      throw const SaveFailure(
        'No answer from the internet. Check before trying again.',
      );
    } on FirebaseException catch (e) {
      throw SaveFailure(switch (e.code) {
        'permission-denied' => 'The database did not allow that.',
        'unavailable' ||
        'deadline-exceeded' => 'No internet connection. Nothing was saved.',
        'resource-exhausted' => 'The free daily database limit is used up.',
        _ => 'Could not save (${e.code}).',
      });
    }
  }

  String get _me {
    final uid = _uid;
    if (uid == null) throw const SaveFailure('You are signed out.');
    return uid;
  }

  @override
  Future<void> sendCommand(String key, Map<String, Object?> fields) {
    final value = {...fields, 'by': _me, 'at': FieldValue.serverTimestamp()};
    return _commit((tx) async {
      tx.set(
        _lab.collection('control').doc('commands'),
        {key: value},
        // Replaces this request whole and leaves the others alone.
        SetOptions(mergeFields: [key]),
      );
    });
  }

  @override
  Future<void> acknowledgeAlert(String id, LabUser by) {
    final doc = _lab.collection('alerts').doc(id);
    return _commit((tx) async {
      final snapshot = await tx.get(doc);
      if (snapshot.data()?['acknowledged'] == true) {
        throw const SaveFailure('Someone is already handling it.');
      }
      tx.update(doc, {
        'acknowledged': true,
        'acknowledgedBy': by.name,
        'acknowledgedById': by.id,
        'acknowledgedAt': FieldValue.serverTimestamp(),
      });
    });
  }

  @override
  Future<void> saveReport(String id, String text) => _commit((tx) async {
    tx.update(_lab.collection('alerts').doc(id), {'report': text});
  });

  static List<Map<String, Object?>> _entries(
    Map<int, List<ScheduleEntry>> week,
  ) => [
    for (final day in week.entries)
      for (final e in day.value)
        {
          'day': day.key,
          'id': e.id,
          'subject': e.subject,
          'start': e.startTime,
          'end': e.endTime,
          'lecturer': e.lecturer,
          'room': e.room,
          'group': e.group,
          'enrolled': e.enrolled,
          'code': e.code,
          'weeks': e.weeks.code,
        },
  ];

  @override
  Future<void> editTimetable(
    String semesterId,
    Map<int, List<ScheduleEntry>> Function(Map<int, List<ScheduleEntry>> week)
    change,
  ) {
    final doc = _lab.collection('semesters').doc(semesterId);
    return _commit((tx) async {
      final snapshot = await tx.get(doc);
      if (!snapshot.exists) {
        throw const SaveFailure('That semester was deleted.');
      }
      final week = change(_week(snapshot.data()));
      tx.update(doc, {
        'entries': _entries(week),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
  }

  @override
  Future<void> saveSemester(Semester semester) => _commit((tx) async {
    tx.set(_lab.collection('semesters').doc(semester.id), {
      'name': semester.name,
      'from': semester.from,
      'to': semester.to,
      'entries': _entries(semester.week),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  });

  @override
  Future<void> removeSemester(String id) =>
      _lab.collection('semesters').doc(id).delete();

  @override
  Future<void> saveHoliday(Holiday h) => _commit((tx) async {
    tx.set(_lab.collection('holidays').doc(h.id), {
      'name': h.name,
      'from': h.from,
      'to': h.to,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  });

  @override
  Future<void> removeHoliday(String id) =>
      _lab.collection('holidays').doc(id).delete();

  bool _movingOld = false;

  /// Before semesters there was one timetable (timetable/week) and one set
  /// of semester days in the settings. The first administrator to open
  /// this version turns them into "Semester 1", once.
  Future<void> _moveOldTimetable() async {
    if (_movingOld) return;
    _movingOld = true;
    try {
      final old = await _lab.collection('timetable').doc('week').get();
      final week = _week(old.data());
      if (week.values.every((d) => d.isEmpty)) return;
      // The old semester days, read here: the settings may not be in yet.
      final s = (await _lab.collection('settings').doc('lab').get()).data();
      final today = LabTime.day(_state.labNow);
      final monday = today.subtract(Duration(days: today.weekday - 1));
      final from = _text(s?['semesterFrom']) ?? LabTime.key(monday);
      final to =
          _text(s?['semesterTo']) ??
          LabTime.key(
            LabTime.dayOf(from).add(const Duration(days: 7 * 20 - 1)),
          );
      await _commit((tx) async {
        final doc = _lab.collection('semesters').doc('sem-1');
        if ((await tx.get(doc)).exists) return;
        tx.set(doc, {
          'name': 'Semester 1',
          'from': from,
          'to': from.compareTo(to) <= 0 ? to : from,
          'entries': _entries(week),
          'updatedAt': FieldValue.serverTimestamp(),
        });
      });
    } catch (error) {
      debugPrint('Old timetable not moved: $error');
      _movingOld = false;
    }
  }

  @override
  Future<void> setClassCancelled(
    String date,
    String entryId,
    String? reason,
    LabUser by, {
    String? semesterId,
  }) {
    final doc = _lab.collection('timetable').doc('cancel-$date');
    return _commit((tx) async {
      // A lecturer shows the class exactly as the semester keeps it; the
      // rules compare it with the stored one and its lecturer with them.
      Map<String, Object?>? proof;
      if (by.role != UserRole.administrator && semesterId != null) {
        final entries = (await tx.get(
          _lab.collection('semesters').doc(semesterId),
        )).data()?['entries'];
        if (entries is List) {
          for (final e in entries) {
            if (e is Map && e['id'] == entryId) {
              proof = {'semester': semesterId, 'entry': e};
              break;
            }
          }
        }
      }
      final kept = (await tx.get(doc)).data()?['classes'];
      final classes = <String, Object?>{
        if (kept is Map)
          for (final e in kept.entries)
            if (e.key is String) e.key as String: e.value,
      };
      if (reason == null) {
        classes.remove(entryId);
      } else {
        classes[entryId] = {'reason': reason, 'by': by.name};
      }
      tx.set(doc, {
        'date': date,
        // What the board reads.
        'ids': classes.keys.toList(),
        'classes': classes,
        'proof': ?proof,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
  }

  @override
  Future<void> createBooking(
    Booking booking, {
    required int? limitMinutes,
    List<Booking> replacing = const [],
  }) {
    final usage = _usage(booking);
    return _commit((tx) async {
      await _checkFree(tx, booking, replacing);
      if (limitMinutes != null) {
        final stored = (await tx.get(usage)).data()?['slots'];
        final slots = <int>{
          if (stored is List) ...stored.whereType<int>(),
          ...booking.slots,
        };
        if (slots.length * Booking.slotMinutes > limitMinutes) {
          throw const SaveFailure(
            'That is now over your daily limit. Try again to ask an '
            'administrator.',
          );
        }
        // The rules accept a half hour only if it is on this list, and the
        // list only up to the limit. An administrator's has no list.
        tx.set(usage, {
          'date': booking.date,
          'byId': booking.byId,
          'slots': slots.toList()..sort(),
        });
      } else if (_role?.isAdmin == false) {
        // No limit set: still counted, in case one is set later.
        tx.set(usage, {
          'date': booking.date,
          'byId': booking.byId,
          'slots': FieldValue.arrayUnion(booking.slots),
        }, SetOptions(merge: true));
      }
      _writeBooking(tx, booking);
    });
  }

  @override
  Future<void> requestBooking(Booking booking) => _commit((tx) async {
    tx.set(_lab.collection('bookingRequests').doc(booking.id), {
      ..._bookingFields(booking),
      'status': RequestState.waiting.name,
      'createdAt': FieldValue.serverTimestamp(),
    });
  });

  @override
  Future<void> approveBooking(
    BookingRequest request,
    LabUser by, {
    List<Booking> replacing = const [],
  }) {
    final booking = request.booking;
    final doc = _lab.collection('bookingRequests').doc(booking.id);
    return _commit((tx) async {
      await _checkWaiting(tx, doc);
      await _checkFree(tx, booking, replacing);
      _writeBooking(tx, booking, approvedBy: by.name);
      // Counts towards that person's day from now on.
      tx.set(_usage(booking), {
        'date': booking.date,
        'byId': booking.byId,
        'slots': FieldValue.arrayUnion(booking.slots),
      }, SetOptions(merge: true));
      tx.update(doc, _decision(RequestState.approved, by));
    });
  }

  @override
  Future<void> declineBooking(BookingRequest request, LabUser by) {
    final doc = _lab.collection('bookingRequests').doc(request.booking.id);
    return _commit((tx) async {
      await _checkWaiting(tx, doc);
      tx.update(doc, _decision(RequestState.declined, by));
    });
  }

  @override
  Future<void> cancelBooking(
    Booking booking,
    Booking removed,
    LabUser by,
    String reason, {
    PersonNotice? notice,
  }) async {
    final usage = _usage(booking);
    // The rules can look up only a few documents in one write, so a person
    // gets a long booking's hours back eight half hours at a time.
    final size = by.role.isAdmin ? 48 : 8;
    final batches = [
      for (var i = 0; i < removed.slots.length; i += size)
        removed.slots.skip(i).take(size).toList(),
    ];
    await _commit((tx) async {
      await _checkStillTheirs(tx, booking.id, removed);
      final counted = (await tx.get(usage)).exists;
      for (final id in removed.documentIds) {
        tx.delete(_lab.collection('bookings').doc(id));
      }
      tx.update(_record(booking.id), {
        'changes': FieldValue.arrayUnion([
          _changeData(ChangeKind.cancelled, removed, by, reason: reason),
        ]),
      });
      if (counted) {
        tx.update(usage, {'slots': FieldValue.arrayRemove(batches.first)});
      }
      if (notice != null) {
        tx.set(_lab.collection('outbox').doc(notice.id), {
          'kind': 'bookingCancelled',
          'toEmail': notice.email,
          'toPhone': notice.phone,
          'subject': notice.subject,
          'text': notice.text,
          'byId': by.id,
          'status': 'waiting',
          'createdAt': FieldValue.serverTimestamp(),
        });
      }
    });
    for (final batch in batches.skip(1)) {
      await _commit((tx) async {
        if (!(await tx.get(usage)).exists) return;
        tx.update(usage, {'slots': FieldValue.arrayRemove(batch)});
      });
    }
  }

  DocumentReference<Map<String, dynamic>> _record(String id) =>
      _lab.collection('bookingRecords').doc(id);

  static Map<String, dynamic> _changeData(
    ChangeKind kind,
    Booking part,
    LabUser by, {
    String reason = '',
    String toName = '',
  }) => {
    'kind': kind.name,
    'start': part.startMinute,
    'end': part.endMinute,
    'byName': by.name,
    'reason': reason,
    'toName': toName,
  };

  Future<void> _checkStillTheirs(
    Transaction tx,
    String bookingId,
    Booking part,
  ) async {
    for (final id in part.documentIds) {
      final doc = await tx.get(_lab.collection('bookings').doc(id));
      if (doc.data()?['bookingId'] != bookingId) {
        throw const SaveFailure('That booking has just changed. Look again.');
      }
    }
  }

  DocumentReference<Map<String, dynamic>> _usage(Booking booking) =>
      _lab.collection('bookingUsage').doc('${booking.date}_${booking.byId}');

  static Map<String, dynamic> _decision(RequestState state, LabUser by) => {
    'status': state.name,
    'decidedBy': by.name,
    'decidedAt': FieldValue.serverTimestamp(),
  };

  Future<void> _checkWaiting(
    Transaction tx,
    DocumentReference<Map<String, dynamic>> doc,
  ) async {
    if ((await tx.get(doc)).data()?['status'] != RequestState.waiting.name) {
      throw const SaveFailure('It has already been decided.');
    }
  }

  Future<void> _checkFree(
    Transaction tx,
    Booking booking,
    List<Booking> replacing,
  ) async {
    final released = {for (final b in replacing) b.id};
    for (final id in booking.documentIds) {
      final doc = await tx.get(_lab.collection('bookings').doc(id));
      if (doc.exists && !released.contains(doc.data()?['bookingId'])) {
        throw const SaveFailure('Someone just booked that time.');
      }
    }
  }

  /// The half hours the board reads, and the record that outlives them.
  void _writeBooking(Transaction tx, Booking booking, {String? approvedBy}) {
    tx.set(_record(booking.id), {
      ..._bookingFields(booking),
      'changes': <Object>[],
      'createdAt': FieldValue.serverTimestamp(),
    });
    for (final slot in booking.slots) {
      tx.set(_lab.collection('bookings').doc('${booking.date}_$slot'), {
        'date': booking.date,
        'slot': slot,
        'bookingId': booking.id,
        'purpose': booking.purpose,
        'byId': booking.byId,
        'byName': booking.byName,
        'approvedBy': ?approvedBy,
        'createdAt': FieldValue.serverTimestamp(),
      });
    }
  }

  @override
  Future<void> saveSettings(LabSettings s) => _commit((tx) async {
    tx.set(_lab.collection('settings').doc('lab'), {
      'name': s.name,
      'building': s.building,
      'roomNumber': s.roomNumber,
      'vacancyMinutes': s.vacancyMinutes,
      'preparationMinutes': s.preparationMinutes,
      'openFromMinute': s.openFromMinute,
      'openToMinute': s.openToMinute,
      'semesterFrom': s.semesterFrom,
      'semesterTo': s.semesterTo,
      'closedWeekdays': s.closedWeekdays.toList()..sort(),
      'bookingLimitMinutes': s.bookingLimitMinutes,
      'bookAheadDays': s.bookAheadDays,
      'smokeAlarmMv': s.smokeAlarmMv,
      'heatAlarmC': s.heatAlarmC,
      'gasRiseMv': s.gasRiseMv,
    }, SetOptions(merge: true));
  });

  @override
  Future<void> saveDevices(List<EquipmentItem> devices) => _commit((tx) async {
    for (final d in devices) {
      tx.set(_lab.collection('devices').doc(d.id), {
        'name': d.name,
        'kind': d.kind.name,
        'zone': d.zone,
        'slot': d.slot,
      });
    }
  });

  @override
  Future<void> removeDevice(String id) => _commit((tx) async {
    tx.delete(_lab.collection('devices').doc(id));
  });

  @override
  Future<void> saveUser(LabUser user) => _commit((tx) async {
    tx.set(_db.doc('users/${user.id}'), {
      'name': user.name,
      'email': user.email,
      'role': user.role.name,
      'phone': user.phone,
    }, SetOptions(merge: true));
  });

  /// After an administrator changed their sign-in email (and opened the
  /// link Firebase sent), the profile shows the new one too.
  void _syncSignInEmail(String uid, LabUser user) {
    final signedInAs = FirebaseAuth.instance.currentUser?.email;
    if (user.role != UserRole.administrator ||
        signedInAs == null ||
        signedInAs.toLowerCase() == user.email.toLowerCase()) {
      return;
    }
    _db.doc('users/$uid').update({'email': signedInAs}).catchError((
      Object error,
    ) {
      debugPrint('Sign-in email not copied to the profile: $error');
    });
  }

  @override
  Future<void> saveSeenNotices(String uid, List<String> keys) =>
      _commit((tx) async {
        tx.update(_db.doc('users/$uid'), {'seenNotices': keys});
      });

  @override
  Future<void> saveMyPhone(String uid, String phone) => _commit((tx) async {
    tx.update(_db.doc('users/$uid'), {'phone': phone});
  });

  @override
  Future<void> saveMyPhoto(String uid, Uint8List jpeg) => _commit((tx) async {
    tx.set(_db.doc('avatars/$uid'), {
      'jpeg': Blob(jpeg),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  });

  @override
  Future<void> removeUser(String id) => _commit((tx) async {
    // Takes away all access. The sign-in account itself can only be deleted
    // in the Firebase console.
    tx.delete(_db.doc('users/$id'));
  });

  @override
  Future<void> reportProblem({
    required String location,
    required String note,
    required LabUser by,
    Uint8List? photoPng,
  }) {
    final doc = _lab.collection('health').doc();
    return _commit((tx) async {
      tx.set(doc, {
        'source': 'user',
        'location': location,
        'note': note,
        'byId': by.id,
        'byName': by.name,
        'status': 'open',
        'hasPhoto': photoPng != null,
        'createdAt': FieldValue.serverTimestamp(),
      });
      if (photoPng != null) {
        tx.set(doc.collection('photo').doc('main'), {
          'png': Blob(photoPng),
          'byId': by.id,
        });
      }
    });
  }

  @override
  Future<void> markFixed(
    String id,
    LabUser by, {
    String note = '',
    Uint8List? photoPng,
  }) => _commit((tx) async {
    final doc = _lab.collection('health').doc(id);
    tx.update(doc, {
      'status': 'fixed',
      'fixedBy': by.name,
      'fixedAt': FieldValue.serverTimestamp(),
      if (note.isNotEmpty) 'fixNote': note,
      if (photoPng != null) 'hasFixPhoto': true,
    });
    if (photoPng != null) {
      tx.set(doc.collection('photo').doc('after'), {
        'png': Blob(photoPng),
        'byId': by.id,
      });
    }
  });

  @override
  Future<void> deleteProblem(String id) async {
    final doc = _lab.collection('health').doc(id);
    final batch = _db.batch()
      ..delete(doc.collection('photo').doc('main'))
      ..delete(doc.collection('photo').doc('after'))
      ..delete(doc);
    await batch.commit();
  }

  @override
  Future<Uint8List?> loadProblemPhoto(String id, {bool after = false}) async {
    final snapshot = await _lab
        .collection('health')
        .doc(id)
        .collection('photo')
        .doc(after ? 'after' : 'main')
        .get();
    final png = snapshot.data()?['png'];
    return png is Blob ? png.bytes : null;
  }
}
