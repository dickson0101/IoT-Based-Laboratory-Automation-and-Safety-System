import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../data/mock_data.dart';
import '../logic/decision_engine.dart';
import '../logic/environment_score.dart';
import '../logic/timetable_csv.dart';
import '../models/device_reading.dart';
import '../models/lab_models.dart';

/// The single source of truth for the demo.
///
/// Every screen reads these same objects, so a change made on one screen is
/// visible on all the others. Everything is held in memory: there is no
/// backend and no persistence, which is what a prototype needs.
///
/// The room conditions below stand in for live sensor readings. On the real
/// system they would arrive from the controller; here they can be moved by
/// hand from the simulation screen so the decision logic can be demonstrated.
class LabState extends ChangeNotifier {
  /// [demoData] seeds the built-in example alerts and timetable, for the
  /// tests and the screenshot preview. The real app starts with neither and
  /// loads the shared ones from the cloud, so nothing fake ever shows up.
  LabState({bool demoData = true}) {
    if (!demoData) {
      alerts.clear();
      schedule.clear();
    }
    // The smoke reading and the smoke alert describe one event, so they start
    // in agreement: an unresolved safety alert means smoke is still present.
    smokeDetected = alerts.any(
      (a) => a.category == AlertCategory.safety && !a.resolved,
    );
    _runAutomation();
  }

  /// Built once, on purpose. Do not replace these lists.
  final List<AlertItem> alerts = MockData.alerts();
  final List<EquipmentItem> equipment = MockData.equipment();
  final List<LabUser> users = MockData.users();

  /// The weekly timetable: 0 is Monday ... 6 is Sunday, each day's classes
  /// in start-time order. The same week repeats.
  final Map<int, List<ScheduleEntry>> schedule = MockData.schedule();

  /// The camera on the installed board. One board is in scope for this
  /// project, so there is one view. Until the board sends a photo this is the
  /// built-in description with no picture.
  List<CameraFeed> get cameras {
    final jpeg = cameraSnapshot;
    final capturedAt = cameraCapturedAt;
    if (jpeg == null || capturedAt == null) return MockData.cameras;

    final base = MockData.cameras.first;
    final age = DateTime.now().difference(capturedAt);
    return [
      CameraFeed(
        id: base.id,
        name: base.name,
        zone: base.zone,
        // The board sends a photo every 15 s; four missed in a row means down.
        state: age < const Duration(minutes: 1)
            ? CameraState.live
            : CameraState.offline,
        lastFrame: age.inSeconds < 60
            ? '${age.inSeconds.clamp(0, 59)}s ago'
            : '${age.inMinutes} min ago',
        resolution: cameraResolution,
        framesPerSecond: 0,
        snapshot: jpeg,
      ),
    ];
  }

  /// The current view of one camera, for screens opened with an older copy.
  CameraFeed cameraById(String id) =>
      cameras.firstWhere((c) => c.id == id, orElse: () => cameras.first);

  /// Where the board serves a fresh picture on the local network, e.g.
  /// http://10.23.199.123/capture; null until the board reports it.
  String? cameraLiveUrl;

  Uint8List? cameraSnapshot;
  DateTime? cameraCapturedAt;
  String cameraResolution = '';

  void applyCameraSnapshot(
    Uint8List jpeg, {
    required DateTime capturedAt,
    required int width,
    required int height,
  }) {
    cameraSnapshot = jpeg;
    cameraCapturedAt = capturedAt;
    cameraResolution = '$width x $height';
    notifyListeners();
  }

  /// The room being monitored. Editable so one build can be pointed at
  /// whichever laboratory it is installed in.
  final LabProfile lab = MockData.labProfile();

  bool automaticMaster = true;

  /// Light or dark. A separate notifier so switching theme rebuilds the app
  /// shell only, not every listener of the lab state. Light by default: dark
  /// text on a light ground is the easiest to read.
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

  // --- Thresholds the administrator can change -----------------------------

  double warningTemperature = MockData.warningTemperature;
  double criticalTemperature = MockData.criticalTemperature;

  /// Cooling switches off again below this. The gap between it and the
  /// warning limit is what stops the compressor cycling around one value.
  double comfortLowTemperature = MockData.comfortLowTemperature;

  /// Below this the lamp comes on; above [brightAboveLux] it goes off again.
  double darkBelowLux = MockData.darkBelowLux.toDouble();
  double brightAboveLux = MockData.brightAboveLux.toDouble();
  double smokeSensitivity = MockData.smokeSensitivity;
  double vacancyTimeoutMinutes = MockData.vacancyTimeoutMinutes.toDouble();
  double roomPreparationMinutes = MockData.roomPreparationMinutes.toDouble();

  // --- Live room conditions ------------------------------------------------

  OccupancyState occupancy = OccupancyState.occupiedActive;
  int minutesEmpty = 0;

  /// How long the room has been occupied, in minutes.
  ///
  /// A PIR cannot count people, so this is what the app can honestly report
  /// instead: that somebody is there, and for how long.
  int minutesOccupied = 45;
  double temperatureC = 24.8;
  double humidityPercent = 58;
  int lightLux = 420;
  bool smokeDetected = false;
  bool classInProgress = true;
  int minutesUntilNextClass = 120;

  static const _engine = DecisionEngine();

  RoomConditions get conditions => RoomConditions(
    occupancy: occupancy,
    minutesEmpty: minutesEmpty,
    temperatureC: temperatureC,
    lightLux: lightLux,
    smokeDetected: smokeDetected,
    classInProgress: classInProgress,
    minutesUntilNextClass: minutesUntilNextClass,
  );

  RoomSettings get settings => RoomSettings(
    warningTemperatureC: warningTemperature,
    vacancyTimeoutMinutes: vacancyTimeoutMinutes,
    preparationMinutes: roomPreparationMinutes,
    comfortLowC: comfortLowTemperature,
    darkBelowLux: darkBelowLux.round(),
    brightAboveLux: brightAboveLux.round(),
  );

  /// Why this device is in the state it is in.
  Decision decisionFor(EquipmentItem item) =>
      _engine.decide(item: item, conditions: conditions, settings: settings);

  /// The rule currently in charge of the room as a whole.
  DecisionRule get activeRule => equipment.isEmpty
      ? DecisionRule.unchanged
      : decisionFor(equipment.first).rule;

  /// Applies the engine's answer to every device left on automatic.
  ///
  /// Devices under manual control are not touched: rule 2 in the ladder exists
  /// precisely so that a person's own choice survives.
  void _runAutomation() {
    for (final item in equipment) {
      if (!item.isAutomatic) continue;
      item.isOn = decisionFor(item).shouldBeOn;
    }
  }

  // --- Live readings for the dashboard -------------------------------------

  List<SensorReading> get liveReadings => [
    SensorReading(
      label: 'Temperature',
      value: temperatureC.toStringAsFixed(1),
      unit: '°C',
      icon: Icons.thermostat_outlined,
      // A warm room is normal here; only the danger level is a problem.
      status: temperatureC >= criticalTemperature
          ? StatusLevel.critical
          : StatusLevel.normal,
      detail: temperatureC >= criticalTemperature
          ? 'Above the ${criticalTemperature.toStringAsFixed(0)} °C danger level'
          : temperatureC >= warningTemperature
          ? 'Cooling runs above ${warningTemperature.toStringAsFixed(0)} °C'
          : 'Below the ${warningTemperature.toStringAsFixed(0)} °C cooling level',
    ),
    SensorReading(
      label: 'Humidity',
      value: humidityPercent.toStringAsFixed(0),
      unit: '%',
      icon: Icons.water_drop_outlined,
      status: StatusLevel.normal,
      detail: 'Comfortable range',
    ),
    SensorReading(
      label: 'Smoke',
      value: smokeDetected ? 'Detected' : 'Normal',
      unit: '',
      icon: Icons.local_fire_department_outlined,
      status: smokeDetected ? StatusLevel.critical : StatusLevel.normal,
      detail: smokeDetected
          ? 'Automatic control suspended'
          : 'No smoke detected',
    ),
    SensorReading(
      label: 'Occupancy',
      value: occupancy.isOccupied ? 'Occupied' : 'Empty',
      unit: '',
      icon: occupancy.isOccupied
          ? Icons.person_outline
          : Icons.person_off_outlined,
      status: StatusLevel.normal,
      detail: occupancy == OccupancyState.occupiedStill
          ? 'Held by the presence sensor'
          : occupancy == OccupancyState.occupiedActive
          ? 'Movement sensor reporting'
          : 'Empty for $minutesEmpty min',
    ),
    SensorReading(
      label: 'Light intensity',
      value: '$lightLux',
      unit: 'lux',
      icon: Icons.light_mode_outlined,
      status: StatusLevel.normal,
      detail: lightLux < 300
          ? 'Below the lamp threshold'
          : 'Adequate for lab work',
    ),
  ];

  // --- Simulation inputs ---------------------------------------------------

  void setOccupancy(OccupancyState value) {
    occupancy = value;
    if (value.isOccupied) {
      minutesEmpty = 0;
    } else {
      minutesOccupied = 0;
    }
    _runAutomation();
    notifyListeners();
  }

  void setMinutesEmpty(int value) {
    minutesEmpty = value;
    if (value > 0) occupancy = OccupancyState.empty;
    _runAutomation();
    notifyListeners();
  }

  void setTemperature(double value) {
    temperatureC = value;
    _runAutomation();
    notifyListeners();
  }

  void setLightLux(int value) {
    lightLux = value;
    _runAutomation();
    notifyListeners();
  }

  /// Turns the smoke reading on or off.
  ///
  /// Detecting smoke does two things, and the second one was missing: it
  /// suspends automatic control, and it raises an alert. Without the alert the
  /// system knows the room is unsafe, stops acting on it, and tells nobody.
  void setSmokeDetected(bool value) {
    final rising = value && !smokeDetected;
    final falling = !value && smokeDetected;
    smokeDetected = value;

    if (rising) _raiseSmokeAlert();
    // Once the air is clear the smoke alerts are over too, so the alert list
    // and the reading never disagree.
    if (falling) {
      for (final a in alerts) {
        if (a.category == AlertCategory.safety) a.resolved = true;
      }
    }

    _runAutomation();
    notifyListeners();
  }

  /// Adds a smoke alert unless one is already waiting.
  ///
  /// Guarded so a reading that flickers does not bury the list under
  /// duplicates of the same event.
  void _raiseSmokeAlert() {
    final alreadyOpen = alerts.any(
      (a) =>
          a.category == AlertCategory.safety && !a.acknowledged && !a.resolved,
    );
    if (alreadyOpen) return;

    final mv = smokeMilliVolts;
    final now = DateTime.now();
    alerts.insert(
      0,
      AlertItem(
        // One id per minute, so two phones raising the same event share a
        // record instead of creating two.
        id: 'smoke-${alertMinuteKey(now)}',
        title: 'Smoke detected',
        description:
            'The smoke sensor reading passed the configured safety '
            'threshold. Automatic control is suspended until the alert is '
            'cleared.',
        category: AlertCategory.safety,
        level: StatusLevel.critical,
        lab: lab.name,
        timestamp: clockLabel(now),
        reading: mv == null
            ? 'Sensitivity set to ${smokeSensitivity.toStringAsFixed(0)}%'
            : 'MQ-2 reading $mv mV (alarm at $smokeAlarmMilliVolts mV)',
        createdAt: now,
      ),
    );
  }

  /// Raises or resolves the temperature alert for a new reading.
  ///
  /// A warm room is ordinary in Malaysia, so passing the cooling level only
  /// switches the cooling on; it raises no alert. Only the danger level,
  /// which a normal room never reaches (overheating equipment or a fire),
  /// raises a red alert. Dropping two degrees below it resolves the alert, so
  /// a reading hovering on the line does not flicker.
  void _checkTemperature() {
    final t = temperatureC;
    final open = alerts
        .where((a) => a.category == AlertCategory.temperature && !a.resolved)
        .firstOrNull;

    if (t < criticalTemperature) {
      if (open != null && t < criticalTemperature - 2) open.resolved = true;
      return;
    }
    if (open != null) return; // already raised

    final now = DateTime.now();
    alerts.insert(
      0,
      AlertItem(
        id: 'temp-critical-${alertMinuteKey(now)}',
        title: 'Temperature danger',
        description:
            'Room temperature passed the danger level. Check for a fire or '
            'overheating equipment.',
        category: AlertCategory.temperature,
        level: StatusLevel.critical,
        lab: lab.name,
        timestamp: clockLabel(now),
        reading:
            '${t.toStringAsFixed(1)} °C '
            '(danger level ${criticalTemperature.toStringAsFixed(0)} °C)',
        createdAt: now,
      ),
    );
  }

  /// Year to minute, e.g. 202611081542, for alert ids.
  static String alertMinuteKey(DateTime t) =>
      '${t.year}${_two(t.month)}${_two(t.day)}${_two(t.hour)}${_two(t.minute)}';

  static String _two(int n) => n.toString().padLeft(2, '0');

  /// A wall-clock label, "Today, 3:42 PM" or "8 Nov, 3:42 PM".
  static String clockLabel(DateTime time) {
    final now = DateTime.now();
    final hour12 = time.hour % 12 == 0 ? 12 : time.hour % 12;
    final minute = _two(time.minute);
    final clock = '$hour12:$minute ${time.hour < 12 ? 'AM' : 'PM'}';
    final sameDay =
        time.year == now.year && time.month == now.month && time.day == now.day;
    if (sameDay) return 'Today, $clock';
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    return '${time.day} ${months[time.month - 1]}, $clock';
  }

  /// Replaces the alert list with the shared one from the cloud.
  ///
  /// Alerts raised here but not stored yet are kept so they are not lost;
  /// the built-in demo alerts (no [AlertItem.createdAt]) are dropped.
  void syncAlerts(List<AlertItem> stored) {
    final storedIds = {for (final a in stored) a.id};
    final pendingLocal = [
      for (final a in alerts)
        if (a.createdAt != null && !storedIds.contains(a.id)) a,
    ];
    alerts
      ..clear()
      ..addAll([...pendingLocal, ...stored]);
    // Until the board reports, the smoke state follows the stored alerts
    // rather than the demo data it started from.
    if (liveUpdatedAt == null) {
      smokeDetected = alerts.any(
        (a) => a.category == AlertCategory.safety && !a.resolved,
      );
      _runAutomation();
    }
    notifyListeners();
  }

  void setClassInProgress(bool value) {
    classInProgress = value;
    _runAutomation();
    notifyListeners();
  }

  // --- Timetable -----------------------------------------------------------

  /// Adds a class to [day], or replaces the one with the same id.
  void putClass(int day, ScheduleEntry entry) {
    final list = [...?schedule[day]];
    final index = list.indexWhere((e) => e.id == entry.id);
    if (index >= 0) {
      list[index] = entry;
    } else {
      list.add(entry);
    }
    list.sort(_byStart);
    schedule[day] = list;
    notifyListeners();
  }

  void removeClass(int day, String id) {
    schedule[day] = [
      for (final e in schedule[day] ?? const <ScheduleEntry>[])
        if (e.id != id) e,
    ];
    notifyListeners();
  }

  /// Replaces the whole week, e.g. from an imported file or the cloud copy.
  void setSchedule(Map<int, List<ScheduleEntry>> week) {
    schedule
      ..clear()
      ..addAll({
        for (final entry in week.entries)
          entry.key: [...entry.value]..sort(_byStart),
      });
    notifyListeners();
  }

  /// Adds every class in [week] to the existing timetable.
  void addToSchedule(Map<int, List<ScheduleEntry>> week) {
    for (final entry in week.entries) {
      schedule[entry.key] = [...?schedule[entry.key], ...entry.value]
        ..sort(_byStart);
    }
    notifyListeners();
  }

  static int _byStart(ScheduleEntry a, ScheduleEntry b) =>
      (TimetableCsv.minutesOf(a.startTime) ?? 0).compareTo(
        TimetableCsv.minutesOf(b.startTime) ?? 0,
      );

  /// Works out from the timetable whether a class is on at [now] and how
  /// long until the next one starts today, which the automation rules use
  /// to prepare the room and to keep it running during a class.
  void updateClassTiming(DateTime now) {
    final today = schedule[now.weekday - 1] ?? const <ScheduleEntry>[];
    final minute = now.hour * 60 + now.minute;
    var inClass = false;
    int? untilNext;
    for (final e in today) {
      final start = TimetableCsv.minutesOf(e.startTime);
      final end = TimetableCsv.minutesOf(e.endTime);
      if (start == null || end == null) continue;
      if (start <= minute && minute < end) inClass = true;
      if (start > minute && (untilNext == null || start - minute < untilNext)) {
        untilNext = start - minute;
      }
    }
    classInProgress = inClass;
    // No more classes today counts as a long way off.
    minutesUntilNextClass = untilNext ?? 24 * 60;
  }

  void setMinutesUntilNextClass(int value) {
    minutesUntilNextClass = value;
    _runAutomation();
    notifyListeners();
  }

  // --- Readings from the controller ----------------------------------------

  /// MQ-2 output at or above this counts as smoke. Set from a gas test with
  /// the 10 kΩ divider: clean air read 526-616 mV, a 2 s puff of lighter gas
  /// read 2,036 mV within seconds and peaked at 2,596 mV. 1,200 mV is about
  /// twice the clean-air level, so humidity drift does not trip it but gas
  /// does at once.
  static const int smokeAlarmMilliVolts = 1200;

  /// When the last reading from the ESP32 was taken; null until one arrives,
  /// which means the values on screen are still the built-in demo values.
  DateTime? liveUpdatedAt;

  DateTime? _occupancyChangedAt;

  /// The latest MQ-2 voltage; null until the board reports one.
  int? smokeMilliVolts;

  /// The last minute or so of uploads (one every 10 s), oldest first, so a
  /// reading can say whether it is rising or falling.
  final List<DeviceReading> recentReadings = [];
  static const _recentLimit = 7;

  /// Which way [valueOf] has moved across [recentReadings]. Changes smaller
  /// than [deadband] count as steady, so sensor noise does not flicker.
  ReadingTrend? trendOf(
    double? Function(DeviceReading reading) valueOf, {
    required double deadband,
  }) {
    final values = [for (final r in recentReadings) ?valueOf(r)];
    if (values.length < 3) return null; // not enough history yet
    final change = values.last - values.first;
    if (change > deadband) return ReadingTrend.rising;
    if (change < -deadband) return ReadingTrend.falling;
    return ReadingTrend.steady;
  }

  /// Takes one upload from the ESP32 and runs it through the same automation
  /// as the simulation inputs above.
  void applyDeviceReading(DeviceReading reading) {
    liveUpdatedAt = reading.recordedAt;
    smokeMilliVolts = reading.smokeMilliVolts;
    updateClassTiming(DateTime.now());
    recentReadings.add(reading);
    if (recentReadings.length > _recentLimit) recentReadings.removeAt(0);

    // A failed sensor read arrives as null; keep the last good value.
    temperatureC = reading.temperatureC ?? temperatureC;
    humidityPercent = reading.humidityPercent ?? humidityPercent;
    lightLux = reading.lightLux?.round() ?? lightLux;

    // The radar holds presence for someone sitting still; the PIR only sees
    // movement. Either one means the room is in use.
    final next = reading.pirMotion
        ? OccupancyState.occupiedActive
        : reading.radarPresent
        ? OccupancyState.occupiedStill
        : OccupancyState.empty;
    if (next.isOccupied != occupancy.isOccupied ||
        _occupancyChangedAt == null) {
      _occupancyChangedAt = reading.recordedAt;
    }
    occupancy = next;
    final minutesInState = reading.recordedAt
        .difference(_occupancyChangedAt!)
        .inMinutes;
    if (occupancy.isOccupied) {
      minutesOccupied = minutesInState;
      minutesEmpty = 0;
    } else {
      minutesEmpty = minutesInState;
      minutesOccupied = 0;
    }

    if (reading.temperatureC != null) _checkTemperature();

    final smoke = reading.smokeMilliVolts >= smokeAlarmMilliVolts;
    if (smoke != smokeDetected) {
      // Raises or clears the alert, then runs automation and notifies.
      setSmokeDetected(smoke);
      return;
    }
    _runAutomation();
    notifyListeners();
  }

  // --- Alerts --------------------------------------------------------------

  int get activeAlertCount =>
      alerts.where((a) => !a.acknowledged && !a.resolved).length;

  AlertItem get latestAlert => alerts.first;

  void acknowledgeAlert(AlertItem alert) {
    alert.acknowledged = true;
    alert.acknowledgedBy = currentUser.name;
    notifyListeners();
  }

  /// Returns how many alerts were acknowledged, so the caller can word its
  /// confirmation without counting them again.
  int acknowledgeAllAlerts() {
    final count = activeAlertCount;
    for (final alert in alerts) {
      if (!alert.acknowledged && !alert.resolved) {
        alert.acknowledged = true;
        alert.acknowledgedBy = currentUser.name;
      }
    }
    if (count > 0) notifyListeners();
    return count;
  }

  // --- Equipment -----------------------------------------------------------

  int get equipmentOnCount => equipment.where((e) => e.isOn).length;

  void setEquipmentOn(EquipmentItem item, bool value) {
    item.isOn = value;
    notifyListeners();
  }

  void setEquipmentAutomatic(EquipmentItem item, bool automatic) {
    item.isAutomatic = automatic;
    // A device put under manual control means the room is no longer fully
    // automatic, so the master switch has to reflect that.
    if (!automatic) {
      automaticMaster = false;
    } else {
      item.isOn = decisionFor(item).shouldBeOn;
    }
    notifyListeners();
  }

  void setEquipmentSetPoint(EquipmentItem item, double value) {
    item.setPoint = value;
    notifyListeners();
  }

  /// Controller output slots no device is using yet, lowest first.
  List<int> get freeSlots {
    final used = {for (final e in equipment) ?e.slot};
    return [
      for (final slot in outputSlots.keys)
        if (!used.contains(slot)) slot,
    ];
  }

  /// Registers a newly wired device. It starts on automatic, so the rules
  /// decide straight away whether it should be on.
  EquipmentItem addEquipment({
    required String name,
    required DeviceKind kind,
    required String zone,
    required int slot,
  }) {
    assert(freeSlots.contains(slot), 'Slot $slot is already in use');
    final item = EquipmentItem(
      id: 'eq-${DateTime.now().millisecondsSinceEpoch}',
      name: name,
      icon: kind.icon,
      zone: zone,
      isOn: false,
      isAutomatic: true,
      kind: kind,
      slot: slot,
      setPoint: kind == DeviceKind.cooling ? 24 : null,
    );
    equipment.add(item);
    _runAutomation();
    notifyListeners();
    return item;
  }

  void removeEquipment(EquipmentItem item) {
    equipment.remove(item);
    notifyListeners();
  }

  /// Makes the device list match the one stored in the cloud, keeping the
  /// on/off and mode of devices that were already here.
  void syncEquipment(List<EquipmentItem> stored) {
    final previous = {for (final e in equipment) e.id: e};
    equipment
      ..clear()
      ..addAll([
        for (final s in stored)
          if (previous[s.id] case final old?)
            (s
              ..isOn = old.isOn
              ..isAutomatic = old.isAutomatic
              ..setPoint = old.setPoint ?? s.setPoint)
          else
            s,
      ]);
    _runAutomation();
    notifyListeners();
  }

  void setAutomaticMaster(bool value) {
    automaticMaster = value;
    if (value) {
      // Returning to automatic hands every device back to the engine.
      for (final item in equipment) {
        item.isAutomatic = true;
      }
      _runAutomation();
    }
    notifyListeners();
  }

  // --- People --------------------------------------------------------------

  /// Whoever is signed in. Falls back to the first account so the app always
  /// has somebody to attribute an action to.
  LabUser get currentUser =>
      users.where((u) => u.isSignedIn).firstOrNull ??
      users.firstOrNull ??
      _guest;

  /// Stands in before the signed-in person's profile has loaded, with the
  /// least access, so nothing is ever allowed by accident.
  static final _guest = LabUser(
    id: 'guest',
    name: 'Guest',
    email: '',
    role: UserRole.viewer,
    isSignedIn: true,
  );

  /// True once the people list comes from real accounts in the cloud. The
  /// demo-only "Sign in as" switch is hidden then: changing who you are means
  /// signing out and in with your own password.
  bool liveAccounts = false;

  /// Makes [me], the profile of the account that just signed in, the person
  /// using the app. Their role decides what they may do.
  void setAccount(LabUser me) {
    liveAccounts = true;
    users.removeWhere((u) => u.id == me.id);
    for (final u in users) {
      u.isSignedIn = false;
    }
    users.insert(0, me..isSignedIn = true);
    notifyListeners();
  }

  /// Replaces the people list with the accounts stored in the cloud.
  void syncUsers(List<LabUser> stored, {required String myId}) {
    liveAccounts = true;
    users
      ..clear()
      ..addAll([for (final u in stored) u..isSignedIn = u.id == myId]);
    notifyListeners();
  }

  /// Whether the signed-in account may operate equipment.
  bool get canControl => currentUser.role.canControlEquipment;

  /// Whether the signed-in account may take ownership of an alert.
  bool get canAcknowledge => currentUser.role.canAcknowledge;

  /// Signs in as [user].
  ///
  /// Guarded because whoever is signed in is whose name goes on an
  /// acknowledgement: letting anyone assume a colleague's identity would make
  /// that record worthless. A shipped build would verify a password here. In a shipped build this is where the password
  /// would be checked.
  bool signInAs(LabUser user, {String? password}) {
    if (!currentUser.role.canManagePeople) return false;
    for (final u in users) {
      u.isSignedIn = identical(u, user);
    }
    notifyListeners();
    return true;
  }

  /// Adds a person. [id] is their account id when a real account was just
  /// created for them.
  void addUser({
    required String name,
    required String email,
    required UserRole role,
    String phone = '',
    String? id,
  }) {
    users.add(
      LabUser(
        id: id ?? 'user-${DateTime.now().microsecondsSinceEpoch}',
        name: name,
        email: email,
        role: role,
        phone: phone,
        // Not notified until an administrator chooses them, so the recipient
        // list is a decision rather than a side effect of adding somebody.
        notifyByEmail: false,
      ),
    );
    notifyListeners();
  }

  void updateUser(
    LabUser user, {
    String? name,
    String? email,
    UserRole? role,
    String? phone,
  }) {
    if (name != null) user.name = name;
    if (email != null) user.email = email;
    if (role != null) user.role = role;
    if (phone != null) {
      user.phone = phone;
      // A number that has been cleared cannot receive anything.
      if (phone.trim().isEmpty) user.notifyByWhatsApp = false;
    }
    notifyListeners();
  }

  /// Which channels one person is reachable on.
  ///
  /// Only an administrator decides who is told, so the caller checks
  /// [canManagePeople] first and this refuses otherwise.
  void setUserChannels(LabUser user, {bool? email, bool? whatsApp}) {
    if (!canManagePeople) return;
    if (email != null) user.notifyByEmail = email;
    if (whatsApp != null) {
      user.notifyByWhatsApp = whatsApp && user.canReceiveWhatsApp;
    }
    notifyListeners();
  }

  /// Everyone who would be told about an alert right now.
  List<LabUser> get alertRecipients =>
      users.where((u) => u.notifyByEmail || u.notifyByWhatsApp).toList();

  /// Staff who can be picked as the lecturer on a timetable entry.
  List<LabUser> get teachingStaff =>
      users.where((u) => u.role.teaches).toList();

  // --- Permissions ---------------------------------------------------------

  bool get canManagePeople => currentUser.role.canManagePeople;

  // --- Environment score ---------------------------------------------------

  /// How good the room is to work in right now, with the reasoning attached.
  EnvironmentScore get environmentScore => EnvironmentScore.from(
    temperatureC: temperatureC,
    warningTemperature: warningTemperature,
    criticalTemperature: criticalTemperature,
    humidityPercent: humidityPercent,
    lightLux: lightLux,
    smokeDetected: smokeDetected,
    occupied: occupancy.isOccupied,
  );

  // --- Alert timing --------------------------------------------------------

  /// How long the controller may go quiet before it is called offline.
  double offlineGraceMinutes = MockData.offlineGraceMinutes.toDouble();

  void setOfflineGraceMinutes(double value) {
    offlineGraceMinutes = value;
    notifyListeners();
  }

  bool get canEditLaboratory => currentUser.role.canEditLaboratory;

  /// Removing the signed-in account would leave nobody to attribute actions
  /// to, so that is refused; the caller reports why.
  bool removeUser(LabUser user) {
    if (user.isSignedIn || users.length <= 1) return false;
    users.remove(user);
    notifyListeners();
    return true;
  }

  // --- Laboratory ----------------------------------------------------------

  /// Capacity and controller are fixed by the hardware, so they are not
  /// parameters here — only what an administrator can actually change.
  void saveLabProfile({
    required String name,
    required String building,
    required String roomNumber,
  }) {
    lab.name = name;
    lab.building = building;
    lab.roomNumber = roomNumber;
    notifyListeners();
  }

  // --- Thresholds ----------------------------------------------------------

  void saveThresholds({
    required double warning,
    required double critical,
    required double smoke,
    required double vacancy,
    required double preparation,
    double? comfortLow,
    double? darkBelow,
    double? brightAbove,
  }) {
    warningTemperature = warning;
    criticalTemperature = critical;
    if (comfortLow != null) comfortLowTemperature = comfortLow;
    if (darkBelow != null) darkBelowLux = darkBelow;
    if (brightAbove != null) brightAboveLux = brightAbove;
    smokeSensitivity = smoke;
    vacancyTimeoutMinutes = vacancy;
    roomPreparationMinutes = preparation;
    // New limits can change what the engine decides, so re-run it.
    _runAutomation();
    notifyListeners();
  }

  void resetThresholds() {
    warningTemperature = MockData.warningTemperature;
    criticalTemperature = MockData.criticalTemperature;
    comfortLowTemperature = MockData.comfortLowTemperature;
    darkBelowLux = MockData.darkBelowLux.toDouble();
    brightAboveLux = MockData.brightAboveLux.toDouble();
    smokeSensitivity = MockData.smokeSensitivity;
    vacancyTimeoutMinutes = MockData.vacancyTimeoutMinutes.toDouble();
    roomPreparationMinutes = MockData.roomPreparationMinutes.toDouble();
    _runAutomation();
    notifyListeners();
  }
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
