import 'package:flutter/material.dart';

import '../models/diagnostic_models.dart';
import '../models/lab_models.dart';

/// Seed content for the laboratory the app opens on.
class MockData {
  const MockData._();

  // --- Laboratory identity -------------------------------------------------

  static const String labName = 'Engineering Lab B-03';
  static const String building = 'Block B, Level 3';
  static const String roomNumber = 'B-03';
  static const int maxCapacity = 30;
  static const String controller = 'ESP32-S3 (camera)';
  static const String lastSync = 'Today, 09:58';
  static const String connectionStatus = 'System Online';

  static const List<String> sensorTypes = [
    'Camera',
    'Occupancy sensor',
    'Temperature and humidity sensor',
    'Smoke sensor',
    'Light sensor',
  ];

  /// The room this installation starts on. Copied into mutable state at
  /// startup so it can be edited from the app.
  static LabProfile labProfile() => LabProfile(
    name: labName,
    building: building,
    roomNumber: roomNumber,
    maxCapacity: maxCapacity,
    controller: controller,
  );

  // --- People --------------------------------------------------------------

  /// Staff with access to this laboratory.
  ///
  /// More than one, and with different roles, because acknowledging an alert
  /// only means something if it can name which colleague took it.
  static List<LabUser> users() => [
    LabUser(
      id: 'user-admin',
      name: 'Dickson Lee',
      email: 'admin@university.edu',
      phone: '+60 12-345 6789',
      role: UserRole.administrator,
      isSignedIn: true,
      notifyByWhatsApp: true,
    ),
    LabUser(
      id: 'user-tech',
      name: 'Nurul Aina',
      email: 'aina.tech@university.edu',
      phone: '+60 13-222 8890',
      role: UserRole.technician,
      notifyByEmail: false,
    ),
    LabUser(
      id: 'user-lect',
      name: 'Dr. Lim',
      email: 'lim@university.edu',
      role: UserRole.viewer,
      notifyByEmail: false,
    ),
    LabUser(
      id: 'user-lect-2',
      name: 'Ms. Aina',
      email: 'aina.lect@university.edu',
      role: UserRole.viewer,
      notifyByEmail: false,
    ),
    LabUser(
      id: 'user-lect-3',
      name: 'Dr. Irene',
      email: 'irene@university.edu',
      role: UserRole.viewer,
      notifyByEmail: false,
    ),
    LabUser(
      id: 'user-lect-4',
      name: 'Mr. Faizal',
      email: 'faizal@university.edu',
      role: UserRole.viewer,
      notifyByEmail: false,
    ),
  ];

  // --- Cameras -------------------------------------------------------------

  /// The camera on the ESP32-S3 board in this room.
  ///
  /// One board is installed for this project, so there is one view. Its state
  /// still matters: an administrator needs to tell "nothing is happening"
  /// apart from "I cannot see what is happening".
  static const List<CameraFeed> cameras = [
    CameraFeed(
      id: 'cam-front',
      name: 'Front of lab',
      zone: 'Overall classroom',
      state: CameraState.live,
      lastFrame: '2s ago',
      resolution: '1280 x 720',
      framesPerSecond: 12,
    ),
  ];

  // --- Dashboard -----------------------------------------------------------

  static const int occupancy = 18;

  static const List<SensorReading> dashboardReadings = [
    SensorReading(
      label: 'Temperature',
      value: '24.8',
      unit: '°C',
      icon: Icons.thermostat_outlined,
      status: StatusLevel.normal,
      detail: 'Below 28 °C warning threshold',
    ),
    SensorReading(
      label: 'Humidity',
      value: '58',
      unit: '%',
      icon: Icons.water_drop_outlined,
      status: StatusLevel.normal,
      detail: 'Comfortable range',
    ),
    SensorReading(
      label: 'Smoke',
      value: 'Normal',
      unit: '',
      icon: Icons.local_fire_department_outlined,
      status: StatusLevel.normal,
      detail: 'No smoke detected',
    ),
    SensorReading(
      label: 'Light intensity',
      value: '420',
      unit: 'lux',
      icon: Icons.light_mode_outlined,
      status: StatusLevel.normal,
      detail: 'Adequate for lab work',
    ),
  ];

  static const ScheduleEntry currentClass = ScheduleEntry(
    id: 'sch-mon-1',
    subject: 'Software Engineering',
    startTime: '10:00 AM',
    endTime: '12:00 PM',
    lecturer: 'Dr. Lim',
    room: labName,
    status: ScheduleStatus.ongoing,
    group: 'Group SE-2A',
    enrolled: 24,
  );

  static const ScheduleEntry nextClass = ScheduleEntry(
    id: 'sch-mon-2',
    subject: 'Database Systems',
    startTime: '2:00 PM',
    endTime: '4:00 PM',
    lecturer: 'Ms. Aina',
    room: labName,
    status: ScheduleStatus.upcoming,
    group: 'Group DB-1B',
    enrolled: 21,
  );

  // --- Timetable -----------------------------------------------------------

  static const List<String> weekdays = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];

  static const List<String> weekdayShort = [
    'Mon',
    'Tue',
    'Wed',
    'Thu',
    'Fri',
    'Sat',
    'Sun',
  ];

  /// Schedule keyed by weekday index (0 = Monday).
  static Map<int, List<ScheduleEntry>> schedule() => {
    0: [currentClass, nextClass],
    1: const [
      ScheduleEntry(
        id: 'sch-tue-1',
        subject: 'Embedded Systems',
        startTime: '9:00 AM',
        endTime: '11:00 AM',
        lecturer: 'Dr. Irene',
        room: labName,
        status: ScheduleStatus.upcoming,
        group: 'Group ES-3A',
      ),
      ScheduleEntry(
        id: 'sch-tue-2',
        subject: 'Computer Networks Lab',
        startTime: '2:00 PM',
        endTime: '5:00 PM',
        lecturer: 'Mr. Faizal',
        room: labName,
        status: ScheduleStatus.upcoming,
        group: 'Group CN-2C',
      ),
    ],
    2: const [
      ScheduleEntry(
        id: 'sch-wed-1',
        subject: 'Database Systems',
        startTime: '10:00 AM',
        endTime: '12:00 PM',
        lecturer: 'Ms. Aina',
        room: labName,
        status: ScheduleStatus.upcoming,
        group: 'Group DB-1B',
      ),
    ],
    3: const [
      ScheduleEntry(
        id: 'sch-thu-1',
        subject: 'Embedded Systems',
        startTime: '9:00 AM',
        endTime: '11:00 AM',
        lecturer: 'Dr. Irene',
        room: labName,
        status: ScheduleStatus.upcoming,
        group: 'Group ES-3B',
      ),
      ScheduleEntry(
        id: 'sch-thu-2',
        subject: 'Software Engineering',
        startTime: '2:00 PM',
        endTime: '4:00 PM',
        lecturer: 'Dr. Lim',
        room: labName,
        status: ScheduleStatus.upcoming,
        group: 'Group SE-2B',
      ),
    ],
    4: const [
      ScheduleEntry(
        id: 'sch-fri-1',
        subject: 'Final Year Project Consultation',
        startTime: '11:00 AM',
        endTime: '1:00 PM',
        lecturer: 'Dr. Lim',
        room: labName,
        status: ScheduleStatus.upcoming,
        group: 'FYP Session 2',
      ),
    ],
    5: const [
      ScheduleEntry(
        id: 'sch-sat-1',
        subject: 'Robotics Club (Open Lab)',
        startTime: '10:00 AM',
        endTime: '1:00 PM',
        lecturer: 'Mr. Faizal',
        room: labName,
        status: ScheduleStatus.upcoming,
        group: 'Student society',
      ),
    ],
    // Sunday is intentionally empty: the room is closed.
    6: const [],
  };

  static const int roomPreparationMinutes = 15;

  // --- Manual control ------------------------------------------------------

  static List<EquipmentItem> equipment() => [
    EquipmentItem(
      id: 'eq-main-light',
      name: 'Main lighting',
      icon: Icons.lightbulb_outline,
      zone: 'Whole room',
      isOn: true,
      isAutomatic: true,
      kind: DeviceKind.light,
      slot: 1,
    ),
    EquipmentItem(
      id: 'eq-front-light',
      name: 'Front-zone lighting',
      icon: Icons.wb_incandescent_outlined,
      zone: 'Front of lab',
      isOn: true,
      isAutomatic: true,
      kind: DeviceKind.light,
      slot: 2,
    ),
    EquipmentItem(
      id: 'eq-rear-light',
      name: 'Rear-zone lighting',
      icon: Icons.wb_incandescent_outlined,
      zone: 'Rear of lab',
      isOn: false,
      isAutomatic: true,
      kind: DeviceKind.light,
      slot: 3,
    ),
    EquipmentItem(
      id: 'eq-aircon',
      name: 'Air conditioner',
      icon: Icons.ac_unit_outlined,
      zone: 'Whole room',
      isOn: true,
      isAutomatic: true,
      kind: DeviceKind.cooling,
      slot: 4,
      setPoint: 24,
    ),
  ];

  // --- Alerts --------------------------------------------------------------

  static List<AlertItem> alerts() => [
    AlertItem(
      id: 'al-1',
      title: 'Smoke detected',
      description:
          'Smoke sensor reading exceeded the configured safety threshold.',
      category: AlertCategory.safety,
      level: StatusLevel.critical,
      lab: labName,
      timestamp: 'Today, 9:42 AM',
      reading: 'Smoke density: 312 ppm (threshold 250 ppm)',
    ),
    AlertItem(
      id: 'al-2',
      title: 'Temperature rising',
      description:
          'Room temperature passed the high-temperature warning threshold.',
      category: AlertCategory.temperature,
      level: StatusLevel.warning,
      lab: labName,
      timestamp: 'Today, 9:35 AM',
      reading: '29.5 °C (warning threshold 28 °C)',
    ),
    AlertItem(
      id: 'al-3',
      title: 'ESP32 connection interrupted',
      description:
          'The controller stopped reporting sensor data for 4 minutes.',
      category: AlertCategory.connectivity,
      level: StatusLevel.offline,
      lab: labName,
      timestamp: 'Yesterday, 4:18 PM',
      reading: 'Last packet received at 4:14 PM',
    ),
    AlertItem(
      id: 'al-4',
      title: 'Temperature returned to normal',
      description: 'Cooling brought the room back below the warning threshold.',
      category: AlertCategory.temperature,
      level: StatusLevel.normal,
      lab: labName,
      timestamp: 'Yesterday, 4:25 PM',
      reading: '26.1 °C',
      acknowledged: true,
      resolved: true,
    ),
  ];

  // --- History and logs ----------------------------------------------------

  static const List<LogEntry> systemLog = [
    LogEntry(
      time: '08:45',
      message: 'Classroom preparation started.',
      icon: Icons.play_circle_outline,
    ),
    LogEntry(
      time: '09:00',
      message: 'Lights and cooling switched on automatically.',
      icon: Icons.bolt_outlined,
    ),
    LogEntry(
      time: '09:52',
      message: 'Occupancy changed to 18 people.',
      icon: Icons.groups_outlined,
    ),
    LogEntry(
      time: '12:10',
      message: 'Room became vacant.',
      icon: Icons.meeting_room_outlined,
    ),
    LogEntry(
      time: '12:20',
      message: 'Lights and cooling switched off.',
      icon: Icons.power_settings_new_outlined,
    ),
  ];

  static const List<TrendPoint> trend = [
    TrendPoint(label: '08:00', temperature: 23.1, occupancy: 0),
    TrendPoint(label: '09:00', temperature: 24.0, occupancy: 6),
    TrendPoint(label: '10:00', temperature: 25.6, occupancy: 18),
    TrendPoint(label: '11:00', temperature: 27.2, occupancy: 22),
    TrendPoint(label: '12:00', temperature: 29.5, occupancy: 14),
    TrendPoint(label: '13:00', temperature: 26.4, occupancy: 2),
    TrendPoint(label: '14:00', temperature: 24.8, occupancy: 18),
  ];

  static const List<String> dateRanges = [
    'Today',
    'Last 7 days',
    'Last 30 days',
  ];

  static const List<String> sensorCategories = [
    'Temperature',
    'Occupancy',
    'Humidity',
    'Light',
  ];

  // --- Diagnostics ---------------------------------------------------------

  /// Faults the controller recorded, newest first.
  ///
  /// One of each kind, because the point of the page is to show that every
  /// failure branch in the control flow leaves a record somebody can read.
  static const List<FaultRecord> faults = [
    FaultRecord(
      id: 'flt-1',
      kind: FaultKind.sensor,
      source: 'Temperature and humidity sensor',
      summary: 'No reading returned',
      detail: 'Read timed out after 2000 ms · 3 consecutive cycles',
      timestamp: 'Today, 10:14 AM',
      outcome: FaultOutcome.recovered,
      attempts: 3,
      fallback: 'Held the last valid reading, 25.1 °C, for 4 minutes',
      durationLabel: '4 min',
    ),
    FaultRecord(
      id: 'flt-2',
      kind: FaultKind.connectivity,
      source: 'ESP32-S3 · WiFi',
      summary: 'Cloud unreachable',
      detail: 'Firebase write refused · no route to host',
      timestamp: 'Today, 09:31 AM',
      outcome: FaultOutcome.recovered,
      attempts: 6,
      fallback: 'Queued 34 readings locally and uploaded them on reconnection',
      durationLabel: '11 min',
    ),
    FaultRecord(
      id: 'flt-3',
      kind: FaultKind.delivery,
      source: 'WhatsApp · Nurul Aina',
      summary: 'Alert not delivered',
      detail: 'Gateway returned 503 · Smoke detected, 9:42 AM',
      timestamp: 'Today, 09:42 AM',
      outcome: FaultOutcome.degraded,
      attempts: 2,
      fallback: 'Delivered by email instead',
    ),
    FaultRecord(
      id: 'flt-4',
      kind: FaultKind.command,
      source: 'App · Dr. Lim',
      summary: 'Command refused',
      detail: 'Turn on air conditioner · account has view-only access',
      timestamp: 'Yesterday, 3:52 PM',
      outcome: FaultOutcome.unresolved,
      fallback: 'Device left as it was, and the reason shown in the app',
    ),
    FaultRecord(
      id: 'flt-5',
      kind: FaultKind.sensor,
      source: 'Light sensor',
      summary: 'Reading out of range',
      detail: 'Returned 65535 lux · above the 20000 lux sensor ceiling',
      timestamp: 'Yesterday, 11:08 AM',
      outcome: FaultOutcome.degraded,
      attempts: 3,
      fallback: 'Marked faulty · lighting held on manual until it recovers',
      durationLabel: '2 h 40 min',
    ),
  ];

  /// What the automatic control decided, and which rule decided it.
  static const List<DecisionRecord> decisions = [
    DecisionRecord(
      timestamp: '10:02',
      device: 'Air conditioner',
      rule: 'Timetable',
      outcome: 'On',
      reason: 'A class is in progress. Cooling is on so the room is ready.',
    ),
    DecisionRecord(
      timestamp: '10:00',
      device: 'Main lighting',
      rule: 'Timetable',
      outcome: 'On',
      reason: 'A class is in progress. The room is dark at 180 lux.',
    ),
    DecisionRecord(
      timestamp: '09:45',
      device: 'Main lighting',
      rule: 'Occupancy',
      outcome: 'On',
      reason:
          'The movement sensor reports somebody in the room, and the room '
          'is dark at 210 lux.',
    ),
    DecisionRecord(
      timestamp: '09:42',
      device: 'All devices',
      rule: 'Safety',
      outcome: 'Held',
      reason:
          'Smoke alert active. Automatic control is suspended until the '
          'alert is cleared.',
    ),
    DecisionRecord(
      timestamp: '08:50',
      device: 'Rear-zone lighting',
      rule: 'Vacancy',
      outcome: 'Off',
      reason: 'The room has read empty for longer than the 10 minute timeout.',
    ),
  ];

  // --- Settings defaults ---------------------------------------------------

  static const double warningTemperature = 28;

  /// Cooling switches off again below this. The gap between the two is what
  /// stops the compressor cycling around a single value.
  static const double comfortLowTemperature = 22;

  /// The lamp comes on below the first and goes off above the second. Two
  /// values, because a lamp changes the reading that judges it.
  static const int darkBelowLux = 300;
  static const int brightAboveLux = 500;
  static const double criticalTemperature = 45;
  static const double smokeSensitivity = 60;
  static const int vacancyTimeoutMinutes = 10;

  /// How long a board may go quiet before it is called offline.
  ///
  /// Without this a single dropped packet would raise an alert, and the app
  /// would cry wolf every time the WiFi hiccuped.
  static const int offlineGraceMinutes = 5;
}
