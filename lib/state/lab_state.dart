import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../data/lab_backend.dart';
import '../data/notify_store.dart';
import '../logic/booking_policy.dart';
import '../logic/free_times.dart';
import '../logic/lab_time.dart';
import '../logic/timetable_csv.dart';
import '../models/booking.dart';
import '../models/lab_models.dart';
import '../models/lab_records.dart';
import '../models/lab_status.dart';
import '../models/semester.dart';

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

  /// The same in demo mode, when the board uploads every second instead of
  /// every 15. Not shorter: one slow request on a weak Wi-Fi holds the next
  /// upload up for more than 10. Not during an alarm: sending the emails and messages can hold
  /// up an upload, and the alarm must stay on the screen.
  static const demoOfflineAfter = Duration(seconds: 20);
  static const commandTimeout = Duration(seconds: 30);

  // --- Account --------------------------------------------------------------

  AccountState account = AccountState.loading;
  LabUser? me;

  bool get isAdmin => me?.role.isAdmin ?? false;
  bool get isStaff => me?.role.isStaff ?? false;

  /// Fixes problems rather than reporting them.
  bool get isTechnician => me?.role == UserRole.technician;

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
    semesters = const [];
    cancelled = const {};
    scheduleLoaded = false;
    bookings = const [];
    bookingsLoaded = false;
    bookingRequests = const [];
    bookingRecords = const [];
    health = const [];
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
    final quick =
        (status?.demo.active ?? false) && !(status?.safety?.isAlarm ?? false);
    final limit = quick ? demoOfflineAfter : offlineAfter;
    bool recent(DateTime? t) => t != null && now.difference(t).abs() <= limit;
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
            'Gas: Low',
            'A little gas. Nobody is told yet; the board keeps checking.',
          ),
        );
      }
      if (safety.level == SafetyLevel.paused) {
        list.add(
          Attention(
            AttentionKind.paused,
            safety.pausedBy == null
                ? 'Alarm closed, still watching'
                : 'Alarm closed by ${safety.pausedBy}, still watching',
            'The gas still reads high. This same gas raises no new alarm; '
            'gas after the air is normal again does.',
          ),
        );
      }
      if (safety.fault) {
        list.add(
          const Attention(
            AttentionKind.fault,
            'Gas sensor not working',
            'Gas cannot be detected until it is repaired.',
          ),
        );
      } else if (safety.warmingUp) {
        list.add(
          const Attention(
            AttentionKind.warmingUp,
            'Gas sensor warming up',
            'Ready once the reading settles, 3 minutes at least. Heat is still '
                'watched.',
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

  /// [holdMinutes] keeps it so that long even when the room looks empty
  /// (someone working still); otherwise it goes back to automatic after 15
  /// minutes of an empty room.
  Future<String?> switchSlot(
    int slot, {
    required bool on,
    int holdMinutes = 0,
  }) {
    if (!isStaff) return _refuse();
    if (holdMinutes < 0 || holdMinutes > 720) {
      return Future.value('Keep it on for 12 hours at most.');
    }
    return _command('slot$slot', {
      'mode': 'manual',
      'on': on,
      if (holdMinutes > 0) 'holdMinutes': holdMinutes,
    });
  }

  Future<String?> setSlotAutomatic(int slot) {
    if (!isStaff) return _refuse();
    return _command('slot$slot', {'mode': 'auto', 'on': false});
  }

  Future<String?> setAllAutomatic() {
    if (!isStaff) return _refuse();
    return _command('allAuto', {});
  }

  /// A technician closes the alarm, whatever the readings: the board does
  /// not wait for the gas to fall.
  Future<String?> checkRoom(CheckOutcome outcome) {
    if (!canHandleAlarms) return _refuse();
    final current = safety;
    if (current == null || !current.canCheck || current.eventId.isEmpty) {
      return Future.value('There is no alarm to close.');
    }
    return _command('roomCheck', {
      'eventId': current.eventId,
      'outcome': outcome.code,
      'byName': me!.name,
    });
  }

  /// A technician found a real problem or fire: High at once, so everybody
  /// is told by app, email and WhatsApp.
  Future<String?> raiseHigh() {
    if (!canHandleAlarms) return _refuse();
    final current = safety;
    if (current == null || !current.canRaise || current.eventId.isEmpty) {
      return Future.value('The alarm is already High.');
    }
    return _command('raiseHigh', {
      'eventId': current.eventId,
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
    if (!canHandleAlarms || alert.isLegacy) return _refuse();
    if (alert.acknowledged) {
      return Future.value('Someone is already handling it.');
    }
    return _save((b) => b.acknowledgeAlert(alert.id, me!));
  }

  Future<String?> saveReport(AlertItem alert, String text) {
    if (!canWriteAlarmReports || alert.isLegacy) return _refuse();
    return _save((b) => b.saveReport(alert.id, text.trim()));
  }

  // --- Timetable ------------------------------------------------------------

  /// Every semester with its own weekly classes, the earliest first.
  List<Semester> semesters = const [];
  bool scheduleLoaded = false;

  void applySemesters(List<Semester> next) {
    semesters = [
      for (final s in next)
        s.copyWith(
          week: {
            for (final entry in s.week.entries)
              entry.key: [...entry.value]..sort(_byStart),
          },
        ),
    ]..sort((a, b) => (a.from ?? '').compareTo(b.from ?? ''));
    scheduleLoaded = true;
    notifyListeners();
  }

  /// One timetable with no dates, as before semesters: every day has it.
  /// For tests and demos.
  void applySchedule(Map<int, List<ScheduleEntry>> week) =>
      applySemesters([Semester(id: 'week', name: 'Timetable', week: week)]);

  /// The semester [day] belongs to, or null between semesters.
  Semester? semesterOn(DateTime day) {
    final key = LabTime.key(day);
    for (final s in semesters) {
      if (s.covers(key)) return s;
    }
    return null;
  }

  /// The semester now, else the next one, else the last one.
  Semester? get currentSemester {
    final today = LabTime.day(labNow);
    final now = semesterOn(today);
    if (now != null) return now;
    final key = LabTime.key(today);
    for (final s in semesters) {
      if ((s.from ?? '').compareTo(key) > 0) return s;
    }
    return semesters.isEmpty ? null : semesters.last;
  }

  /// This semester's weekly classes, 0 is Monday ... 6 is Sunday.
  Map<int, List<ScheduleEntry>> get schedule =>
      semesterOn(LabTime.day(labNow))?.week ?? const {};

  static const _noSemester =
      'That day is in no semester. Add the semester first.';

  Semester? _target(Semester? into) => into ?? semesterOn(LabTime.day(labNow));

  static int _byStart(ScheduleEntry a, ScheduleEntry b) =>
      (TimetableCsv.minutesOf(a.startTime) ?? 0).compareTo(
        TimetableCsv.minutesOf(b.startTime) ?? 0,
      );

  Future<String?> putClass(int day, ScheduleEntry entry, {Semester? into}) {
    if (!isStaff) return _refuse();
    final semester = _target(into);
    if (semester == null) return Future.value(_noSemester);
    return _save(
      (b) => b.editTimetable(
        semester.id,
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
  Future<String?> moveClass(
    int fromDay,
    int toDay,
    ScheduleEntry moved, {
    Semester? into,
  }) {
    if (!isStaff) return _refuse();
    final semester = _target(into);
    if (semester == null) return Future.value(_noSemester);
    return _save(
      (b) => b.editTimetable(semester.id, (week) {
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

  Future<String?> removeClass(int day, String id, {Semester? into}) {
    if (!isStaff) return _refuse();
    final semester = _target(into);
    if (semester == null) return Future.value(_noSemester);
    return _save(
      (b) => b.editTimetable(
        semester.id,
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

  /// The weekly classes on [day], from the semester it belongs to: none
  /// between semesters.
  List<ScheduleEntry> classesOn(DateTime day) {
    final semester = semesterOn(day);
    if (semester == null || holidayOn(day) != null) return const [];
    return [
      for (final e in semester.week[day.weekday - 1] ?? const <ScheduleEntry>[])
        if (semester.holds(e, day)) e,
    ];
  }

  /// Adds or changes a semester's name and days; its classes stay. A new
  /// one may start with a copy of [copyFrom]'s classes.
  Future<String?> saveSemester(Semester semester, {Semester? copyFrom}) {
    if (!isAdmin) return _refuse();
    final name = semester.name.trim();
    final from = semester.from, to = semester.to;
    if (name.isEmpty) return Future.value('Give the semester a name.');
    if (name.length > Semester.maxName) {
      return Future.value(
        'Keep the name under ${Semester.maxName} characters.',
      );
    }
    if (from == null || to == null) {
      return Future.value('Pick the first and the last day.');
    }
    if (from.compareTo(to) > 0) {
      return Future.value('The last day is before the first.');
    }
    final days = DateTime.parse('${to}T00:00:00Z')
        .difference(DateTime.parse('${from}T00:00:00Z'))
        .inDays;
    if (days >= Semester.maxDays) {
      return Future.value('A semester is at most a year.');
    }
    final saved = semester.copyWith(
      name: name,
      week: copyFrom?.week ?? semester.week,
    );
    for (final other in semesters) {
      if (other.id != semester.id && other.overlaps(saved)) {
        return Future.value(
          'Those days overlap ${other.name} (${other.dates}). '
          'Each day belongs to one semester.',
        );
      }
    }
    return _save((b) => b.saveSemester(saved));
  }

  /// A new id for a semester: short, and only what the rules accept.
  String newSemesterId() => 's${now.millisecondsSinceEpoch.toRadixString(36)}';

  Future<String?> removeSemester(Semester semester) {
    if (!isAdmin) return _refuse();
    return _save((b) => b.removeSemester(semester.id));
  }

  /// Public holidays and other closed days, the earliest first.
  List<Holiday> holidays = const [];

  void applyHolidays(List<Holiday> next) {
    holidays = [...next]..sort((a, b) => a.from.compareTo(b.from));
    notifyListeners();
  }

  /// The closed days [day] is in, or null.
  Holiday? holidayOn(DateTime day) {
    final key = LabTime.key(day);
    for (final h in holidays) {
      if (h.covers(key)) return h;
    }
    return null;
  }

  /// Why [day] cannot be booked at all, or null: a holiday, or a weekday
  /// the lab is always closed on.
  String? closedReason(DateTime day) {
    if (holidayOn(day) case final h?) return 'Closed: ${h.name}';
    if (settings.closedWeekdays.contains(day.weekday - 1)) {
      return 'Closed on ${LabTime.weekdays[day.weekday - 1]}s';
    }
    return null;
  }

  /// Bookings still to come that fall on closed days.
  List<Booking> bookingsOnClosedDays() => [
    for (final b in bookings)
      if (!hasEnded(b) && closedReason(b.day) != null) b,
  ];

  String newHolidayId() => 'h${now.millisecondsSinceEpoch.toRadixString(36)}';

  Future<String?> saveHoliday(Holiday holiday) {
    if (!isAdmin) return _refuse();
    final name = holiday.name.trim();
    if (name.isEmpty) return Future.value('Give it a name.');
    if (name.length > Holiday.maxName) {
      return Future.value('Keep the name under ${Holiday.maxName} characters.');
    }
    if (holiday.from.isEmpty || holiday.to.isEmpty) {
      return Future.value('Pick the first and the last day.');
    }
    if (holiday.from.compareTo(holiday.to) > 0) {
      return Future.value('The last day is before the first.');
    }
    return _save(
      (b) => b.saveHoliday(
        Holiday(id: holiday.id, name: name, from: holiday.from, to: holiday.to),
      ),
    );
  }

  Future<String?> removeHoliday(Holiday holiday) {
    if (!isAdmin) return _refuse();
    return _save((b) => b.removeHoliday(holiday.id));
  }

  /// Several at once.
  Future<String?> removeHolidays(Iterable<Holiday> picked) {
    if (!isAdmin) return _refuse();
    return _save(
      (b) => Future.wait([for (final h in picked) b.removeHoliday(h.id)]),
    );
  }

  /// Date ("2026-12-02") -> class id -> why it is cancelled that day.
  Map<String, Map<String, String>> cancelled = const {};

  void applyCancellations(Map<String, Map<String, String>> next) {
    cancelled = next;
    notifyListeners();
  }

  /// Why [entry] does not happen on [day], or null when it does.
  String? cancelReason(DateTime day, ScheduleEntry entry) =>
      cancelled[LabTime.key(day)]?[entry.id];

  /// Administrators and staff (a lecturer away, say) cancel a class for
  /// one day, or put it back; students do not.
  bool get canCancelClasses =>
      me?.role == UserRole.administrator || me?.role == UserRole.viewer;

  /// An administrator cancels any class; a lecturer only their own (the
  /// class's lecturer is their name).
  bool canCancelClass(ScheduleEntry entry) =>
      isAdmin ||
      (me?.role == UserRole.viewer && sameName(entry.lecturer, me!.name));

  static bool sameName(String a, String b) =>
      a.trim().toLowerCase() == b.trim().toLowerCase() && a.trim().isNotEmpty;

  /// Only a technician answers an alarm: says he or she is on it, checks
  /// the room, decides whether there is a problem, and closes it or raises
  /// it to High (supervisor's review, 2026-12-19). Everybody else is told
  /// what is happening.
  bool get canHandleAlarms => me?.role == UserRole.technician;

  /// Staff may write what happened afterwards.
  bool get canWriteAlarmReports => me != null && me!.role != UserRole.student;

  /// Administrators and technicians mark problems fixed; everybody else
  /// reports them.
  bool get canFixProblems =>
      me?.role == UserRole.administrator || me?.role == UserRole.technician;

  Future<String?> cancelClass(
    DateTime day,
    ScheduleEntry entry,
    String reason,
  ) {
    final me = this.me;
    if (!canCancelClass(entry) || me == null) return _refuse();
    return _save(
      (b) => b.setClassCancelled(
        LabTime.key(day),
        entry.id,
        reason.trim(),
        me,
        semesterId: semesterOn(day)?.id,
      ),
    );
  }

  Future<String?> restoreClass(DateTime day, ScheduleEntry entry) {
    final me = this.me;
    if (!canCancelClass(entry) || me == null) return _refuse();
    return _save(
      (b) => b.setClassCancelled(
        LabTime.key(day),
        entry.id,
        null,
        me,
        semesterId: semesterOn(day)?.id,
      ),
    );
  }

  Future<String?> importClasses(
    Map<int, List<ScheduleEntry>> imported, {
    required bool replace,
    Semester? into,
  }) {
    if (!isStaff) return _refuse();
    final semester = _target(into);
    if (semester == null) return Future.value(_noSemester);
    return _save(
      (b) => b.editTimetable(
        semester.id,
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

  BookingPolicy get policy =>
      _policy ??= BookingPolicy(bookings: bookings, records: bookingRecords);

  /// The half hour now running.
  int get _currentSlotStart => LabTime.minuteOf(labNow) ~/ 30 * 30;

  bool hasEnded(Booking b) =>
      !now.isBefore(LabTime.moment(b.date, b.endMinute));

  bool hasStarted(Booking b) =>
      !now.isBefore(LabTime.moment(b.date, b.startMinute));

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
  /// Bookings the weekly [classes] would sit on; with [within], only on the
  /// days of that semester.
  List<Booking> bookingsUnder(
    Map<int, List<ScheduleEntry>> classes, {
    Semester? within,
  }) => [
    for (final b in bookings)
      if (!hasEnded(b) && (within == null || within.covers(b.date)))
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
      LabTime.day(labNow).add(Duration(days: settings.bookAheadDays));

  /// What can still be booked on [day], on the half hour.
  List<TimeRange> freeTimesOn(DateTime day) {
    if (!scheduleLoaded || !bookingsLoaded) return const [];
    final today = LabTime.day(labNow);
    final theDay = LabTime.day(day);
    if (theDay.isBefore(today)) return const [];
    if (!isAdmin && theDay.isAfter(lastBookableDay)) return const [];
    if (closedReason(theDay) != null) return const [];

    final busy = <TimeRange>[
      for (final s in _classesOn(day)) (start: s.start, end: s.end),
      for (final b in bookingsOn(day)) (start: b.startMinute, end: b.endMinute),
    ];
    var from = settings.openFromMinute;
    if (theDay == today) {
      final minute = LabTime.minuteOf(labNow);
      if (minute + 1 > from) from = minute + 1;
    }
    from = ((from + 29) ~/ 30) * 30;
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

  /// Over the daily limit. An administrator never asks themselves.
  bool needsApproval(DateTime day, int start, int end) {
    final user = me;
    if (user == null || user.role.isAdmin) return false;
    final limit = settings.bookingLimitMinutes;
    if (limit <= 0) return false;
    return bookedMinutes(day, user.id) + end - start > limit;
  }

  bool _fits(DateTime day, int start, int end) => freeTimesOn(day).any(
    (free) =>
        start % 30 == 0 &&
        end % 30 == 0 &&
        end > start &&
        start >= free.start &&
        end <= free.end,
  );

  /// The booking, or request still waiting, that [userId] has not finished
  /// yet. One at a time: a new one only once it is over or cancelled, so
  /// nobody can line up booking after booking.
  Booking? openBookingOf(String userId) {
    final open =
        [
          for (final b in bookings)
            if (b.byId == userId && !hasEnded(b)) b,
          for (final r in bookingRequests)
            if (r.isWaiting && r.booking.byId == userId && !hasEnded(r.booking))
              r.booking,
        ]..sort((a, b) {
          final byDate = a.date.compareTo(b.date);
          return byDate != 0 ? byDate : a.startMinute.compareTo(b.startMinute);
        });
    return open.isEmpty ? null : open.first;
  }

  /// Why [open] stops a new booking.
  static String oneAtATime(Booking open) =>
      'You already have a booking: ${LabTime.date(open.day)}, '
      '${LabTime.clock(open.startMinute)} to ${LabTime.clock(open.endMinute)}. '
      'One at a time: use it or cancel it, then book again.';

  /// Books at once up to the daily limit, and asks an administrator above
  /// it. The database refuses an overlap. Anyone but an administrator has
  /// one booking at a time.
  Future<String?> book({
    required DateTime day,
    required int start,
    required int end,
    required String purpose,
  }) {
    final user = me;
    if (user == null) return _refuse();
    if (!user.role.isAdmin) {
      final open = openBookingOf(user.id);
      if (open != null) return Future.value(oneAtATime(open));
    }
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
    return _save(
      (b) => b.createBooking(
        booking,
        limitMinutes: user.role.isAdmin || limit <= 0 ? null : limit,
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
    return _save((b) => b.approveBooking(request, me!));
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
    final notice = booking.byId == me!.id
        ? null
        : noticeFor(booking, removed, text);
    return _save(
      (b) => b.cancelBooking(booking, removed, me!, text, notice: notice),
    );
  }

  /// The person whose booking it is, when this phone knows them.
  LabUser? ownerOf(Booking booking) {
    for (final u in users) {
      if (u.id == booking.byId) return u;
    }
    return null;
  }

  /// Whether the board can tell [booking]'s owner when it is cancelled.
  bool canNotifyOwner(Booking booking) {
    final u = ownerOf(booking);
    return u != null &&
        (NotifyList.cleanEmail(u.email) != null ||
            NotifyList.cleanPhone(u.phone) != null);
  }

  /// The email and WhatsApp message telling the owner that an administrator
  /// cancelled [removed] of [booking], and why; null without a way to reach
  /// them.
  PersonNotice? noticeFor(Booking booking, Booking removed, String reason) {
    final u = ownerOf(booking);
    if (u == null) return null;
    final email = NotifyList.cleanEmail(u.email) ?? '';
    final phone = NotifyList.cleanPhone(u.phone) ?? '';
    if (email.isEmpty && phone.isEmpty) return null;
    final when =
        '${LabTime.date(booking.day)}, ${LabTime.clock(removed.startMinute)} '
        'to ${LabTime.clock(removed.endMinute)}';
    var text =
        'Your booking of ${settings.title} on $when ("${booking.purpose}") '
        'was cancelled by ${me!.name}. Reason: $reason. These hours do not '
        'count against you. Open the Laboratory System app to book another time.';
    if (text.length > PersonNotice.maxText) {
      text = '${text.substring(0, PersonNotice.maxText - 3)}...';
    }
    return PersonNotice(
      id: 'c-${booking.id}-${removed.startMinute}',
      email: email,
      phone: phone,
      subject: 'Booking cancelled: ${settings.title}',
      text: text,
    );
  }

  /// Bookings of [userId]'s that somebody else cancelled, from the last
  /// week, the newest first: the app shows each once.
  List<(BookingRecord, BookingChange)> cancelledForMe(String userId) {
    final since = LabTime.key(
      LabTime.day(labNow).subtract(const Duration(days: 7)),
    );
    return [
      for (final r in bookingRecords)
        if (r.booking.byId == userId && r.booking.date.compareTo(since) >= 0)
          for (final c in r.changes)
            if (c.kind == ChangeKind.cancelled && c.byName != r.booking.byName)
              (r, c),
    ]..sort((a, b) => b.$1.booking.date.compareTo(a.$1.booking.date));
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

  Future<String?> markFixed(
    HealthItem item, {
    String note = '',
    Uint8List? photoPng,
  }) {
    if (!canFixProblems) return _refuse();
    final text = note.trim();
    if (text.length > 300) return Future.value('Keep it under 300 characters.');
    return _save(
      (b) => b.markFixed(item.id, me!, note: text, photoPng: photoPng),
    );
  }

  /// Only an administrator removes a record, for example a false report.
  bool get canDeleteProblems => isAdmin;

  Future<String?> deleteProblem(HealthItem item) {
    if (!canDeleteProblems) return _refuse();
    return _save((b) => b.deleteProblem(item.id));
  }

  // --- Outputs ---------------------------------------------------------------

  /// Whether this person may switch [device] now. Cooling stays off while an
  /// alarm is at High.
  bool canSwitch(EquipmentItem device, SlotStatus? slot) =>
      isStaff &&
      slot != null &&
      (device.isLight || !(safety?.isHigh ?? false)) &&
      commandState('slot${device.slot}') != CommandState.waiting;

  // --- People ---------------------------------------------------------------

  List<LabUser> users = const [];

  void applyUsers(List<LabUser> next) {
    users = [...next]..sort((a, b) => a.name.compareTo(b.name));
    notifyListeners();
  }

  /// Lecturers named in [classes] with no account by that name: they could
  /// not cancel their own classes. Administrators count as having one.
  List<String> lecturersWithoutAccount(Map<int, List<ScheduleEntry>> classes) {
    final known = [
      for (final u in users)
        if (u.role == UserRole.viewer || u.role == UserRole.administrator)
          u.name,
    ];
    final missing = <String>[];
    for (final day in classes.values) {
      for (final e in day) {
        final name = e.lecturer.trim();
        if (name.isEmpty) continue;
        if (known.any((k) => sameName(k, name))) continue;
        if (missing.any((m) => sameName(m, name))) continue;
        missing.add(name);
      }
    }
    return missing;
  }

  /// Who can be picked as a class's lecturer.
  List<LabUser> get teachingStaff => [
    for (final user in users)
      if (user.role == UserRole.viewer) user,
  ];

  /// Saves a profile. A phone number must be a Malaysian mobile number, and
  /// is kept as digits with the country code, the way WhatsApp needs it.
  Future<String?> saveUser(LabUser user) {
    if (!isAdmin) return _refuse();
    if (user.id == me!.id && user.role != me!.role) {
      return Future.value('Another administrator must change your role.');
    }
    var saved = user;
    if (user.phone.trim().isNotEmpty) {
      final phone = NotifyList.cleanPhone(user.phone);
      if (phone == null) return Future.value(NotifyList.phoneHint);
      saved = user.copyWith(phone: phone);
    }
    return _save((b) => b.saveUser(saved));
  }

  /// Everybody's profile photo, by user id.
  Map<String, Uint8List> avatars = const {};

  void applyAvatars(Map<String, Uint8List> next) {
    avatars = next;
    notifyListeners();
  }

  /// Anyone changes their own phone number: a Malaysian mobile number, or
  /// none. Kept as digits with the country code.
  /// Remembers on the account that these cancellations were shown.
  Future<String?> markNoticesSeen(Iterable<String> keys) {
    final user = me;
    if (user == null) return _refuse();
    final all = {...user.seenNotices, ...keys}.toList();
    final kept = all.length > 50 ? all.sublist(all.length - 50) : all;
    return _save((b) => b.saveSeenNotices(user.id, kept));
  }

  /// An administrator changes their own name.
  Future<String?> saveMyName(String text) {
    final user = me;
    if (user == null || !isAdmin) return _refuse();
    final name = text.trim();
    if (name.isEmpty) return Future.value('Enter a name.');
    if (name.length > 60) return Future.value('Keep it under 60 characters.');
    return _save((b) => b.saveUser(user.copyWith(name: name)));
  }

  Future<String?> saveMyPhone(String text) {
    final user = me;
    if (user == null) return _refuse();
    final phone = text.trim().isEmpty ? '' : NotifyList.cleanPhone(text);
    if (phone == null) return Future.value(NotifyList.phoneHint);
    return _save((b) => b.saveMyPhone(user.id, phone));
  }

  /// Anyone changes their own profile photo (small, already sized down).
  Future<String?> saveMyPhoto(Uint8List jpeg) {
    final user = me;
    if (user == null) return _refuse();
    if (jpeg.length > 150000) {
      return Future.value('That picture is too big. Choose another.');
    }
    return _save((b) => b.saveMyPhoto(user.id, jpeg));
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
  paused,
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
