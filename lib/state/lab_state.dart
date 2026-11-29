import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../data/lab_backend.dart';
import '../logic/booking_policy.dart';
import '../logic/free_times.dart';
import '../logic/lab_time.dart';
import '../logic/timetable_csv.dart';
import '../models/booking.dart';
import '../models/lab_models.dart';
import '../models/lab_records.dart';
import '../models/lab_status.dart';

/// Whether the signed-in account may use the app.
enum AccountState { loading, ready, noProfile, unknownRole }

/// The one-glance answer on Home.
enum HomeLook { loading, normal, attention, danger }

/// Where a request sent to the board stands.
enum CommandState { none, waiting, accepted, refused, noAnswer }

class _Request {
  _Request(this.id, this.sentAt);

  final String id;
  final DateTime sentAt;
  bool? accepted;
}

/// What every screen reads.
///
/// It holds what the cloud last said and passes taps on to the [LabBackend].
/// It decides no output and raises no alarm: the board does both.
class LabState extends ChangeNotifier {
  LabState({this.backend, DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  LabBackend? backend;
  final DateTime Function() _clock;

  DateTime get now => _clock();
  DateTime get labNow => LabTime.wall(now);

  /// Over this with no upload and the board counts as offline.
  static const offlineAfter = Duration(seconds: 60);
  static const commandTimeout = Duration(seconds: 30);

  // --- Account --------------------------------------------------------------

  AccountState account = AccountState.loading;
  LabUser? me;

  bool get isAdmin => me?.role.isAdmin ?? false;
  bool get isStaff => me?.role.isStaff ?? false;

  void applyAccount(AccountState state, [LabUser? user]) {
    account = state;
    me = state == AccountState.ready ? user : null;
    if (state != AccountState.ready) _clearData();
    notifyListeners();
  }

  /// Forgets everything when somebody signs out, so the next person on the
  /// phone never sees the last one's data or acts with their role.
  void clear() {
    account = AccountState.loading;
    me = null;
    _clearData();
    notifyListeners();
  }

  void _clearData() {
    status = null;
    _freshAt = null;
    photo = null;
    settings = const LabSettings();
    alerts = const [];
    _devices = const [];
    schedule = const {};
    cancelled = const {};
    scheduleLoaded = false;
    bookings = const [];
    bookingsLoaded = false;
    bookingRequests = const [];
    bookingRecords = const [];
    health = const [];
    attendance = const [];
    _policy = null;
    users = const [];
    failedLoads.clear();
    _requests.clear();
    _statusLoaded = false;
  }

  // --- The board ------------------------------------------------------------

  LabStatus? status;

  /// When this phone saw a new upload arrive. It covers a phone whose clock
  /// is wrong; the first snapshot after opening may be old, so it never sets
  /// this.
  DateTime? _freshAt;

  void applyStatus(LabStatus? next, {bool fromCache = false}) {
    final before = status?.updatedAt;
    final after = next?.updatedAt;
    if (!fromCache &&
        before != null &&
        after != null &&
        after.isAfter(before)) {
      _freshAt = now;
    }
    status = next;
    if (next == null) _freshAt = null;
    for (final entry in _requests.entries) {
      final result = next?.lastCommands[entry.key];
      if (result != null && result.id == entry.value.id) {
        entry.value.accepted = result.accepted;
      }
    }
    notifyListeners();
  }

  /// Called every few seconds, so "offline" appears without a new upload.
  void tick() => notifyListeners();

  bool get online {
    bool recent(DateTime? t) =>
        t != null && now.difference(t).abs() <= offlineAfter;
    return status != null && (recent(status?.updatedAt) || recent(_freshAt));
  }

  /// The board's safety state. Null when there is no current one: old data
  /// decides nothing.
  SafetyStatus? get safety => online ? status?.safety : null;

  HomeLook get look {
    if (status == null) {
      return failedLoads.contains('status') || _statusLoaded
          ? HomeLook.attention
          : HomeLook.loading;
    }
    if (safety?.isAlarm ?? false) return HomeLook.danger;
    return urgent.isEmpty ? HomeLook.normal : HomeLook.attention;
  }

  /// What is wrong with the lab right now. A repair waiting or a list that
  /// failed to load is worth a line, but does not make the lab "Check
  /// needed": people read that as the room being unsafe.
  List<Attention> get urgent => [
    for (final item in attention)
      if (item.kind != AttentionKind.health &&
          item.kind != AttentionKind.loadFailed)
        item,
  ];

  bool _statusLoaded = false;

  /// The cloud answered that the board has never uploaded.
  void applyNoStatus() {
    _statusLoaded = true;
    applyStatus(null);
  }

  /// Why Home is yellow, most urgent first.
  List<Attention> get attention {
    final list = <Attention>[];
    final current = status;
    if (current == null) {
      if (failedLoads.contains('status') || _statusLoaded) {
        list.add(
          const Attention(AttentionKind.noData, 'No data from the board'),
        );
      }
    } else if (!online) {
      final at = current.updatedAt;
      final since = at == null ? '' : ' since ${LabTime.stamp(at, now)}';
      final wasAlarm = current.safety?.isAlarm ?? false;
      list.add(
        Attention(
          AttentionKind.offline,
          'Board offline$since',
          wasAlarm
              ? 'An alarm was active when it last reported. Check the room.'
              : 'Safety and readings are unknown until it reports again.',
        ),
      );
    } else if (current.safety == null) {
      list.add(
        const Attention(
          AttentionKind.unknown,
          'Safety status unknown',
          'The board needs the v2.1 program.',
        ),
      );
    } else {
      final safety = current.safety!;
      if (safety.level == SafetyLevel.suspected) {
        list.add(
          const Attention(
            AttentionKind.suspected,
            'Possible smoke',
            'The board is checking. Look at the camera.',
          ),
        );
      }
      if (safety.fault) {
        list.add(
          const Attention(
            AttentionKind.fault,
            'Smoke sensor not working',
            'Smoke cannot be detected until it is repaired.',
          ),
        );
      } else if (safety.warmingUp) {
        list.add(
          const Attention(
            AttentionKind.warmingUp,
            'Smoke sensor warming up',
            'About 3 minutes. Heat is still watched.',
          ),
        );
      }
      if (current.temperatureC == null) {
        list.add(
          const Attention(
            AttentionKind.fault,
            'Temperature sensor not answering',
            'Overheating cannot be detected until it answers.',
          ),
        );
      }
    }
    final open = openHealth.length;
    if (open > 0) {
      list.add(
        Attention(
          AttentionKind.health,
          open == 1 ? '1 thing to repair' : '$open things to repair',
          openHealth.first.note,
        ),
      );
    }
    if (failedLoads.any((name) => name != 'status')) {
      list.add(
        const Attention(
          AttentionKind.loadFailed,
          'Some information could not be loaded',
          'Check the internet connection. It retries by itself.',
        ),
      );
    }
    return list;
  }

  /// Parts of the cloud data that failed to load.
  final Set<String> failedLoads = {};

  void setLoadFailed(String name, {required bool failed}) {
    final changed = failed ? failedLoads.add(name) : failedLoads.remove(name);
    if (changed) notifyListeners();
  }

  // --- Camera ---------------------------------------------------------------

  CameraPhoto? photo;

  void applyPhoto(CameraPhoto? next) {
    photo = next;
    notifyListeners();
  }

  // --- Devices --------------------------------------------------------------

  List<EquipmentItem> _devices = const [];

  void applyDevices(List<EquipmentItem> next) {
    _devices = [...next]..sort((a, b) => a.slot.compareTo(b.slot));
    notifyListeners();
  }

  static const standardDevices = [
    EquipmentItem(id: 'slot-1', name: 'Main', kind: DeviceKind.light, slot: 1),
    EquipmentItem(id: 'slot-2', name: 'Front', kind: DeviceKind.light, slot: 2),
    EquipmentItem(id: 'slot-3', name: 'Rear', kind: DeviceKind.light, slot: 3),
    EquipmentItem(
      id: 'slot-4',
      name: 'Cooling',
      kind: DeviceKind.cooling,
      slot: 4,
    ),
  ];

  /// The registered devices. With none registered the board uses its
  /// standard four, so those are shown, but only if the board reports them.
  List<EquipmentItem> get devices {
    if (_devices.isNotEmpty) return _devices;
    final slots = status?.slots ?? const <int, SlotStatus>{};
    return [
      for (final device in standardDevices)
        if (slots[device.slot] case final slot? when slot.kind != 'none')
          device,
    ];
  }

  List<int> get freeSlots {
    final used = {for (final d in devices) d.slot};
    return [
      for (final slot in outputSlots.keys)
        if (!used.contains(slot)) slot,
    ];
  }

  Future<String?> saveDevice(EquipmentItem device) {
    if (!isAdmin) return _refuse();
    final clash = devices.any(
      (d) => d.slot == device.slot && d.id != device.id,
    );
    if (clash) return Future.value('That output is already in use.');
    // Saving the first one also saves the standard ones, or the board would
    // take the single saved device for the whole list.
    final toSave = _devices.isNotEmpty
        ? [device]
        : [
            for (final d in devices)
              if (d.id != device.id) d,
            device,
          ];
    return _save((b) => b.saveDevices(toSave));
  }

  Future<String?> removeDevice(EquipmentItem device) {
    if (!isAdmin) return _refuse();
    if (_devices.length <= 1) {
      return Future.value('At least one device must stay registered.');
    }
    return _save((b) => b.removeDevice(device.id));
  }

  // --- Requests to the board ------------------------------------------------

  final Map<String, _Request> _requests = {};
  int _requestCount = 0;

  CommandState commandState(String key) {
    final request = _requests[key];
    if (request == null) return CommandState.none;
    if (request.accepted case final accepted?) {
      return accepted ? CommandState.accepted : CommandState.refused;
    }
    return now.difference(request.sentAt) > commandTimeout
        ? CommandState.noAnswer
        : CommandState.waiting;
  }

  Future<String?> _command(String key, Map<String, Object?> fields) async {
    final target = backend;
    if (!online || status?.safety == null) {
      return 'The board is offline. Nothing was sent.';
    }
    if (target == null) return 'Not connected.';
    final id = '${now.microsecondsSinceEpoch}-${_requestCount++}';
    final request = _Request(id, now);
    _requests[key] = request;
    notifyListeners();
    final error = await _save((b) => b.sendCommand(key, {'id': id, ...fields}));
    if (error != null && identical(_requests[key], request)) {
      _requests.remove(key);
      notifyListeners();
    }
    return error;
  }

  Future<String?> switchSlot(int slot, {required bool on}) {
    if (!isStaff) return _refuse();
    return _command('slot$slot', {'mode': 'manual', 'on': on});
  }

  Future<String?> setSlotAutomatic(int slot) {
    if (!isStaff) return _refuse();
    return _command('slot$slot', {'mode': 'auto', 'on': false});
  }

  Future<String?> setAllAutomatic() {
    if (!isStaff) return _refuse();
    return _command('allAuto', {});
  }

  Future<String?> checkRoom(CheckOutcome outcome) {
    if (!isStaff) return _refuse();
    final current = safety;
    if (current == null || !current.canCheck || current.eventId.isEmpty) {
      return Future.value('The readings have not recovered yet.');
    }
    return _command('roomCheck', {
      'eventId': current.eventId,
      'outcome': outcome.code,
      'byName': me!.name,
    });
  }

  Future<String?> setDemo({required bool on, int minute = -1}) {
    if (!isAdmin) return _refuse();
    return _command('demo', {'on': on, 'minute': minute});
  }

  // --- Alerts ---------------------------------------------------------------

  /// Newest first.
  List<AlertItem> alerts = const [];

  void applyAlerts(List<AlertItem> next) {
    alerts = [...next]..sort((a, b) => b.occurredAt.compareTo(a.occurredAt));
    notifyListeners();
  }

  /// The alert of the state the board is in. Old records can never stand in
  /// for it, or block it.
  AlertItem? get currentAlert {
    final id = safety?.eventId ?? '';
    if (id.isEmpty) return null;
    for (final alert in alerts) {
      if (alert.id == id && !alert.isLegacy) return alert;
    }
    return null;
  }

  Future<String?> acknowledge(AlertItem alert) {
    if (!isStaff || alert.isLegacy) return _refuse();
    if (alert.acknowledged) {
      return Future.value('Someone is already handling it.');
    }
    return _save((b) => b.acknowledgeAlert(alert.id, me!));
  }

  Future<String?> saveReport(AlertItem alert, String text) {
    if (!isStaff || alert.isLegacy) return _refuse();
    return _save((b) => b.saveReport(alert.id, text.trim()));
  }

  // --- Timetable ------------------------------------------------------------

  /// 0 is Monday ... 6 is Sunday, each day in start-time order.
  Map<int, List<ScheduleEntry>> schedule = const {};
  bool scheduleLoaded = false;

  void applySchedule(Map<int, List<ScheduleEntry>> week) {
    schedule = {
      for (final entry in week.entries)
        entry.key: [...entry.value]..sort(_byStart),
    };
    scheduleLoaded = true;
    notifyListeners();
  }

  static int _byStart(ScheduleEntry a, ScheduleEntry b) =>
      (TimetableCsv.minutesOf(a.startTime) ?? 0).compareTo(
        TimetableCsv.minutesOf(b.startTime) ?? 0,
      );

  Future<String?> putClass(int day, ScheduleEntry entry) {
    if (!isStaff) return _refuse();
    return _save(
      (b) => b.editTimetable(
        (week) => {
          ...week,
          day: [
            for (final e in week[day] ?? const <ScheduleEntry>[])
              if (e.id != entry.id) e,
            entry,
          ]..sort(_byStart),
        },
      ),
    );
  }

  /// Moves a weekly class to another day and time in one change, so it is
  /// never in both places or in neither.
  Future<String?> moveClass(int fromDay, int toDay, ScheduleEntry moved) {
    if (!isStaff) return _refuse();
    return _save(
      (b) => b.editTimetable((week) {
        final next = {
          for (final e in week.entries)
            e.key: [
              for (final c in e.value)
                if (c.id != moved.id) c,
            ],
        };
        next[toDay] = [...?next[toDay], moved]..sort(_byStart);
        if (fromDay != toDay) next[fromDay] = [...?next[fromDay]];
        return next;
      }),
    );
  }

  Future<String?> removeClass(int day, String id) {
    if (!isStaff) return _refuse();
    return _save(
      (b) => b.editTimetable(
        (week) => {
          ...week,
          day: [
            for (final e in week[day] ?? const <ScheduleEntry>[])
              if (e.id != id) e,
          ],
        },
      ),
    );
  }

  /// The weekly classes on [day]: none outside the semester.
  List<ScheduleEntry> classesOn(DateTime day) =>
      settings.inSemester(LabTime.key(day))
      ? schedule[day.weekday - 1] ?? const []
      : const [];

  /// Date ("2026-12-02") -> class id -> why it is cancelled that day.
  Map<String, Map<String, String>> cancelled = const {};

  void applyCancellations(Map<String, Map<String, String>> next) {
    cancelled = next;
    notifyListeners();
  }

  /// Why [entry] does not happen on [day], or null when it does.
  String? cancelReason(DateTime day, ScheduleEntry entry) =>
      cancelled[LabTime.key(day)]?[entry.id];

  Future<String?> cancelClass(
    DateTime day,
    ScheduleEntry entry,
    String reason,
  ) {
    final me = this.me;
    if (!isStaff || me == null) return _refuse();
    return _save(
      (b) => b.setClassCancelled(LabTime.key(day), entry.id, reason.trim(), me),
    );
  }

  Future<String?> restoreClass(DateTime day, ScheduleEntry entry) {
    final me = this.me;
    if (!isStaff || me == null) return _refuse();
    return _save(
      (b) => b.setClassCancelled(LabTime.key(day), entry.id, null, me),
    );
  }

  Future<String?> importClasses(
    Map<int, List<ScheduleEntry>> imported, {
    required bool replace,
  }) {
    if (!isStaff) return _refuse();
    return _save(
      (b) => b.editTimetable(
        (week) => replace
            ? imported
            : {
                for (var day = 0; day < 7; day++)
                  day: [...?week[day], ...?imported[day]]..sort(_byStart),
              },
      ),
    );
  }

  // --- Bookings -------------------------------------------------------------

  List<Booking> bookings = const [];
  bool bookingsLoaded = false;

  void applyBookings(List<Booking> next) {
    bookings = next;
    _policy = null;
    bookingsLoaded = true;
    notifyListeners();
  }

  /// Staff get everybody's recent ones; anyone else only their own.
  List<BookingRecord> bookingRecords = const [];

  void applyBookingRecords(List<BookingRecord> next) {
    bookingRecords = next;
    _policy = null;
    notifyListeners();
  }

  BookingPolicy? _policy;

  BookingPolicy get policy => _policy ??= BookingPolicy(
    bookings: bookings,
    records: bookingRecords,
    attendance: attendance,
  );

  BookingOutcome outcomeOf(BookingRecord record) => policy.outcome(record, now);

  DateTime? approvalNeededUntil(String userId) =>
      policy.approvalNeededUntil(userId, now);

  /// The half hour now running.
  int get _currentSlotStart => LabTime.minuteOf(labNow) ~/ 30 * 30;

  bool _isToday(String date) => date == LabTime.key(labNow);

  bool hasEnded(Booking b) =>
      !now.isBefore(LabTime.moment(b.date, b.endMinute));

  bool hasStarted(Booking b) =>
      !now.isBefore(LabTime.moment(b.date, b.startMinute));

  /// Someone may book over [b]: nobody came for 30 minutes and nobody is in
  /// now. An offline board could have an arrival still to report, so never
  /// while it is offline.
  bool canTakeOver(Booking b) =>
      online &&
      status?.occupied == false &&
      b.byId != me?.id &&
      policy.isReleased(b, now);

  List<Booking> bookingsOn(DateTime day) {
    final key = LabTime.key(day);
    return [
      for (final b in bookings)
        if (b.date == key) b,
    ]..sort((a, b) => a.startMinute.compareTo(b.startMinute));
  }

  /// Classes and bookings on [day], in start-time order.
  List<RoomSession> sessionsOn(DateTime day) => [
    ..._classesOn(day),
    for (final b in bookingsOn(day))
      RoomSession(
        b.purpose,
        b.startMinute,
        b.endMinute,
        b.byName,
        isBooking: true,
      ),
  ]..sort((a, b) => a.start.compareTo(b.start));

  List<RoomSession> _classesOn(DateTime day) => [
    for (final e in classesOn(day))
      if (TimetableCsv.minutesOf(e.startTime) case final start?)
        if (TimetableCsv.minutesOf(e.endTime) case final end?)
          RoomSession(e.subject, start, end, e.lecturer, isBooking: false),
  ];

  /// Somebody is using the lab with nothing booked and no class on.
  bool get inUseUnbooked {
    if (!online || status?.occupied != true) return false;
    if (!scheduleLoaded || !bookingsLoaded) return false;
    final minute = LabTime.minuteOf(labNow);
    return !sessionsOn(labNow).any((s) => s.start <= minute && minute < s.end);
  }

  /// Bookings that classes like these would sit on top of.
  List<Booking> bookingsUnder(Map<int, List<ScheduleEntry>> classes) => [
    for (final b in bookings)
      if (!hasEnded(b))
        if ((classes[b.day.weekday - 1] ?? const <ScheduleEntry>[]).any((e) {
          final start = TimetableCsv.minutesOf(e.startTime);
          final end = TimetableCsv.minutesOf(e.endTime);
          return start != null &&
              end != null &&
              start < b.endMinute &&
              b.startMinute < end;
        }))
          b,
  ];

  /// The last day this person may book.
  DateTime get lastBookableDay =>
      LabTime.day(labNow).add(const Duration(days: BookingPolicy.daysAhead));

  /// What can still be booked on [day], on the half hour.
  List<TimeRange> freeTimesOn(DateTime day) {
    if (!scheduleLoaded || !bookingsLoaded) return const [];
    final today = LabTime.day(labNow);
    final theDay = LabTime.day(day);
    if (theDay.isBefore(today)) return const [];
    if (!isAdmin && theDay.isAfter(lastBookableDay)) return const [];

    final released = bookingsOn(day).where(canTakeOver).toList();
    final busy = <TimeRange>[
      for (final s in _classesOn(day)) (start: s.start, end: s.end),
      for (final b in bookingsOn(day))
        if (!released.contains(b)) (start: b.startMinute, end: b.endMinute),
    ];
    var from = settings.openFromMinute;
    if (theDay == today) {
      final minute = LabTime.minuteOf(labNow);
      if (minute + 1 > from) from = minute + 1;
    }
    from = ((from + 29) ~/ 30) * 30;
    if (theDay == today) {
      // What an absent person left can be taken from the half hour running.
      final slot = _currentSlotStart;
      final left = released.any(
        (b) => b.startMinute <= slot && slot < b.endMinute,
      );
      final clear = !busy.any((r) => r.start < slot + 30 && slot < r.end);
      if (left && clear && slot >= settings.openFromMinute) from = slot;
    }
    if (from >= settings.openToMinute) return const [];
    final free = freeTimes(
      busy: busy,
      openFrom: from,
      openTo: settings.openToMinute,
    );
    return [
      for (final range in free)
        if (startChoices(range).isNotEmpty)
          (start: startChoices(range).first, end: (range.end ~/ 30) * 30),
    ];
  }

  int bookedMinutes(DateTime day, String userId) =>
      policy.countedSlots(LabTime.key(day), userId).length *
      Booking.slotMinutes;

  /// Over the daily limit, or after too many no-shows. An administrator
  /// never asks themselves.
  bool needsApproval(DateTime day, int start, int end) {
    final user = me;
    if (user == null || user.role.isAdmin) return false;
    if (approvalNeededUntil(user.id) != null) return true;
    final limit = settings.bookingLimitMinutes;
    if (limit <= 0) return false;
    return bookedMinutes(day, user.id) + end - start > limit;
  }

  List<Booking> _replacedBy(Booking booking) => [
    for (final b in bookingsOn(booking.day))
      if (_sameTime(b, booking) && canTakeOver(b)) b,
  ];

  bool _fits(DateTime day, int start, int end) => freeTimesOn(day).any(
    (free) =>
        start % 30 == 0 &&
        end % 30 == 0 &&
        end > start &&
        start >= free.start &&
        end <= free.end,
  );

  /// Books at once up to the daily limit, and asks an administrator above
  /// it. The database refuses an overlap.
  Future<String?> book({
    required DateTime day,
    required int start,
    required int end,
    required String purpose,
  }) {
    final user = me;
    if (user == null) return _refuse();
    final text = purpose.trim();
    if (text.isEmpty) return Future.value('Say what the lab is for.');
    if (text.length > 80) return Future.value('Keep it under 80 characters.');
    if (!_fits(day, start, end)) {
      return Future.value('That time is no longer free.');
    }
    final booking = Booking(
      id: _newBookingId(),
      date: LabTime.key(day),
      startMinute: start,
      endMinute: end,
      purpose: text,
      byId: user.id,
      byName: user.name,
    );
    if (needsApproval(day, start, end)) {
      final alreadyAsked = requestsOn(day).any(
        (r) =>
            r.isWaiting &&
            r.booking.byId == user.id &&
            r.booking.startMinute < end &&
            r.booking.endMinute > start,
      );
      if (alreadyAsked) {
        return Future.value('You have already asked for that time.');
      }
      return _save((b) => b.requestBooking(booking));
    }
    final limit = settings.bookingLimitMinutes;
    final replacing = _replacedBy(booking);
    return _save(
      (b) => b.createBooking(
        booking,
        limitMinutes: user.role.isAdmin || limit <= 0 ? null : limit,
        replacing: replacing,
      ),
    );
  }

  /// An administrator gets everybody's; anyone else only their own.
  List<BookingRequest> bookingRequests = const [];

  void applyBookingRequests(List<BookingRequest> next) {
    bookingRequests = [...next]
      ..sort((a, b) {
        final byDate = a.booking.date.compareTo(b.booking.date);
        return byDate != 0
            ? byDate
            : a.booking.startMinute.compareTo(b.booking.startMinute);
      });
    notifyListeners();
  }

  List<BookingRequest> requestsOn(DateTime day) {
    final key = LabTime.key(day);
    return [
      for (final r in bookingRequests)
        if (r.booking.date == key) r,
    ];
  }

  /// Still to be decided and still possible, the first asked first.
  ///
  /// Requests whose time was booked or has begun are left out, so approving
  /// one of thirty does not leave twenty-nine to decline. If that booking is
  /// cancelled they come back in the same order.
  List<BookingRequest> get waitingRequests => [
    for (final r in bookingRequests)
      if (canApprove(r)) r,
  ]..sort(_byAsked);

  /// The document id settles a tie, so every phone shows the same order.
  static int _byAsked(BookingRequest a, BookingRequest b) {
    final x = a.requestedAt, y = b.requestedAt;
    final byTime = x == null
        ? (y == null ? 0 : 1)
        : y == null
        ? -1
        : x.compareTo(y);
    return byTime != 0 ? byTime : a.booking.id.compareTo(b.booking.id);
  }

  static bool _sameTime(Booking a, Booking b) =>
      a.date == b.date &&
      a.startMinute < b.endMinute &&
      b.startMinute < a.endMinute;

  /// 1 is next. Only requests wanting some of the same time are in one line.
  int linePosition(BookingRequest request) =>
      1 +
      waitingRequests
          .where(
            (other) =>
                _sameTime(other.booking, request.booking) &&
                _byAsked(other, request) < 0,
          )
          .length;

  int waitingBehind(BookingRequest request) => waitingRequests
      .where(
        (other) =>
            _sameTime(other.booking, request.booking) &&
            _byAsked(other, request) > 0,
      )
      .length;

  final _random = Random();

  /// Short enough for the board's field, and only what the rules accept.
  String _newBookingId() =>
      'b${now.millisecondsSinceEpoch.toRadixString(36)}'
      '${_random.nextInt(0x7FFFFFFF).toRadixString(36)}';

  bool canApprove(BookingRequest request) =>
      request.isWaiting &&
      _fits(
        request.booking.day,
        request.booking.startMinute,
        request.booking.endMinute,
      );

  Future<String?> approveBooking(BookingRequest request) {
    if (!isAdmin) return _refuse();
    if (!canApprove(request)) {
      return Future.value('That time is no longer free.');
    }
    if (linePosition(request) > 1) {
      return Future.value(
        'Someone asked first. Approve or decline theirs first.',
      );
    }
    final replacing = _replacedBy(request.booking);
    return _save((b) => b.approveBooking(request, me!, replacing: replacing));
  }

  Future<String?> declineBooking(BookingRequest request) {
    if (!isAdmin) return _refuse();
    if (!request.isWaiting) {
      return Future.value('It has already been decided.');
    }
    return _save((b) => b.declineBooking(request, me!));
  }

  /// An administrator until it ends; the person who booked, before it
  /// starts. Cancelled in time, it is never a no-show.
  bool canCancel(Booking b) {
    if (isAdmin) return !hasEnded(b);
    return b.byId == me?.id && !hasStarted(b);
  }

  Future<String?> cancelBooking(Booking booking, {String reason = ''}) {
    if (!canCancel(booking)) return _refuse();
    final text = reason.trim();
    if (booking.byId != me!.id && text.isEmpty) {
      return Future.value('Say why, so they know.');
    }
    if (text.length > 80) return Future.value('Keep it under 80 characters.');
    // Once it has begun only the rest goes: what was used stays on record.
    final removed = hasStarted(booking)
        ? booking.part(
            start: _currentSlotStart > booking.startMinute
                ? _currentSlotStart
                : booking.startMinute,
          )
        : booking;
    return _save((b) => b.cancelBooking(booking, removed, me!, text));
  }

  bool canGive(Booking b) => isAdmin && !hasEnded(b);

  /// Where a handover may begin: never in a half hour that is over, but the
  /// one running counts, since it is urgent.
  List<int> giveStarts(Booking b) {
    var from = b.startMinute;
    if (_isToday(b.date) && _currentSlotStart > from) from = _currentSlotStart;
    return [for (var m = from; m < b.endMinute; m += Booking.slotMinutes) m];
  }

  /// An administrator gives all or part of a booking to a lecturer. No limit
  /// applies.
  Future<String?> giveBooking(
    Booking booking, {
    required LabUser to,
    required int start,
    required int end,
    required String reason,
  }) {
    if (!canGive(booking)) return _refuse();
    if (to.role != UserRole.viewer || to.id == booking.byId) {
      return Future.value('Pick another person who is a lecturer.');
    }
    final text = reason.trim();
    if (text.isEmpty) return Future.value('Say why, so the student knows.');
    if (text.length > 80) return Future.value('Keep it under 80 characters.');
    if (!giveStarts(booking).contains(start) ||
        end <= start ||
        end > booking.endMinute ||
        end % Booking.slotMinutes != 0) {
      return Future.value('That time is not part of this booking any more.');
    }
    final gift = Booking(
      id: _newBookingId(),
      date: booking.date,
      startMinute: start,
      endMinute: end,
      purpose: text,
      byId: to.id,
      byName: to.name,
    );
    // The rest is a new booking: the board must not call its owner absent
    // from a time that was given away.
    final tail = end < booking.endMinute
        ? booking.part(id: _newBookingId(), start: end)
        : null;
    return _save(
      (b) => b.giveBooking(
        original: booking,
        gift: gift,
        tail: tail,
        by: me!,
        reason: text,
      ),
    );
  }

  Future<String?> excuseBooking(BookingRecord record) {
    if (!isAdmin) return _refuse();
    if (record.excusedBy != null) {
      return Future.value('It has already been excused.');
    }
    return _save((b) => b.excuseBooking(record, me!));
  }

  // --- Settings -------------------------------------------------------------

  LabSettings settings = const LabSettings();

  void applySettings(LabSettings next) {
    settings = next;
    notifyListeners();
  }

  Future<String?> saveSettings(LabSettings next) {
    if (!isAdmin) return _refuse();
    if (next.openToMinute <= next.openFromMinute) {
      return Future.value('Closing time must be after opening time.');
    }
    return _save((b) => b.saveSettings(next));
  }

  // --- Equipment health -----------------------------------------------------

  List<HealthItem> health = const [];

  List<HealthItem> get openHealth => [
    for (final item in health)
      if (item.open) item,
  ];

  void applyHealth(List<HealthItem> next) {
    health = next;
    notifyListeners();
  }

  Future<String?> reportProblem({
    required String location,
    required String note,
    Uint8List? photoPng,
  }) {
    final user = me;
    if (user == null) return _refuse();
    if (location.trim().isEmpty || note.trim().isEmpty) {
      return Future.value('Say where it is and what is wrong.');
    }
    if (note.trim().length > 300) {
      return Future.value('Keep it under 300 characters.');
    }
    return _save(
      (b) => b.reportProblem(
        location: location.trim(),
        note: note.trim(),
        by: user,
        photoPng: photoPng,
      ),
    );
  }

  Future<String?> markFixed(HealthItem item) {
    if (!isStaff) return _refuse();
    return _save((b) => b.markFixed(item.id, me!));
  }

  // --- Attendance -----------------------------------------------------------

  List<AttendanceItem> attendance = const [];

  void applyAttendance(List<AttendanceItem> next) {
    attendance = next;
    _policy = null;
    notifyListeners();
  }

  // --- People ---------------------------------------------------------------

  List<LabUser> users = const [];

  void applyUsers(List<LabUser> next) {
    users = [...next]..sort((a, b) => a.name.compareTo(b.name));
    notifyListeners();
  }

  /// Who can be picked as a class's lecturer.
  List<LabUser> get teachingStaff => [
    for (final user in users)
      if (user.role == UserRole.viewer) user,
  ];

  Future<String?> saveUser(LabUser user) {
    if (!isAdmin) return _refuse();
    if (user.id == me!.id && user.role != me!.role) {
      return Future.value('Another administrator must change your role.');
    }
    return _save((b) => b.saveUser(user));
  }

  Future<String?> removeUser(LabUser user) {
    if (!isAdmin) return _refuse();
    if (user.id == me!.id) {
      return Future.value('You cannot remove your own account.');
    }
    return _save((b) => b.removeUser(user.id));
  }

  // --- Saving ---------------------------------------------------------------

  Future<String?> _refuse() => Future.value('Your role cannot do that.');

  /// Null when saved, otherwise why not.
  Future<String?> _save(Future<void> Function(LabBackend) write) async {
    final target = backend;
    if (target == null) return 'Not connected.';
    try {
      await write(target);
      return null;
    } on SaveFailure catch (e) {
      return e.message;
    } catch (error) {
      debugPrint('Could not save: $error');
      return 'Could not save. Try again.';
    }
  }

  // --- Appearance -----------------------------------------------------------

  /// A separate notifier, so switching theme rebuilds the app shell only.
  final ValueNotifier<ThemeMode> themeMode = ValueNotifier(ThemeMode.light);

  bool get isDarkMode => themeMode.value == ThemeMode.dark;

  void toggleThemeMode() {
    themeMode.value = isDarkMode ? ThemeMode.light : ThemeMode.dark;
  }

  @override
  void dispose() {
    themeMode.dispose();
    super.dispose();
  }
}

enum AttentionKind {
  offline,
  noData,
  unknown,
  suspected,
  fault,
  warmingUp,
  health,
  loadFailed,
}

/// One line of Home's yellow card.
class Attention {
  const Attention(this.kind, this.title, [this.detail]);

  final AttentionKind kind;
  final String title;
  final String? detail;
}

/// A class or a booking on one date.
class RoomSession {
  const RoomSession(
    this.title,
    this.start,
    this.end,
    this.who, {
    required this.isBooking,
  });

  final String title;
  final int start;
  final int end;
  final String who;
  final bool isBooking;
}

/// Puts a [LabState] in the widget tree so any screen below can reach it.
///
/// Because this is an [InheritedNotifier], a widget that calls [LabScope.of]
/// is rebuilt automatically whenever the state calls `notifyListeners`.
class LabScope extends InheritedNotifier<LabState> {
  const LabScope({super.key, required LabState state, required super.child})
    : super(notifier: state);

  static LabState of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<LabScope>();
    assert(scope != null, 'No LabScope found above this widget.');
    return scope!.notifier!;
  }
}
