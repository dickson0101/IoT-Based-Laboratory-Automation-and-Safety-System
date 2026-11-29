// Opens every screen at the two target phone sizes, at normal and large
// text, in light and dark. A render overflow fails the test by itself.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:lab_monitoring_system/models/booking.dart';
import 'package:lab_monitoring_system/models/lab_models.dart';
import 'package:lab_monitoring_system/models/lab_records.dart';
import 'package:lab_monitoring_system/models/lab_status.dart';
import 'package:lab_monitoring_system/logic/timetable_photo.dart';
import 'package:lab_monitoring_system/data/notify_store.dart';
import 'package:lab_monitoring_system/screens/alert_report_screen.dart';
import 'package:lab_monitoring_system/screens/alerts_screen.dart';
import 'package:lab_monitoring_system/screens/automation_settings_screen.dart';
import 'package:lab_monitoring_system/screens/booking_change_sheets.dart';
import 'package:lab_monitoring_system/screens/booking_requests_screen.dart';
import 'package:lab_monitoring_system/screens/camera_screen.dart';
import 'package:lab_monitoring_system/screens/class_form_sheet.dart';
import 'package:lab_monitoring_system/screens/demo_screen.dart';
import 'package:lab_monitoring_system/screens/device_setup_screen.dart';
import 'package:lab_monitoring_system/screens/devices_screen.dart';
import 'package:lab_monitoring_system/screens/health_screen.dart';
import 'package:lab_monitoring_system/screens/history_screen.dart';
import 'package:lab_monitoring_system/screens/home_screen.dart';
import 'package:lab_monitoring_system/screens/lab_settings_screen.dart';
import 'package:lab_monitoring_system/screens/login_screen.dart';
import 'package:lab_monitoring_system/screens/main_shell.dart';
import 'package:lab_monitoring_system/screens/more_screen.dart';
import 'package:lab_monitoring_system/screens/notification_settings_screen.dart';
import 'package:lab_monitoring_system/screens/photo_import_screen.dart';
import 'package:lab_monitoring_system/screens/people_screen.dart';
import 'package:lab_monitoring_system/screens/report_problem_screen.dart';
import 'package:lab_monitoring_system/screens/timetable_screen.dart';
import 'package:lab_monitoring_system/state/lab_state.dart';
import 'package:lab_monitoring_system/theme/app_theme.dart';

import 'support/example_lab.dart';

LabState busyLab() => exampleLab(status: exampleStatus(manual: true))
  ..applyHealth([
    HealthItem(
      id: 'h1',
      fromBoard: true,
      location: 'MQ-2',
      note:
          'The smoke sensor has read high for 30 minutes with no alarm. '
          'Check its divider wiring.',
      open: true,
      createdAt: exampleNow,
    ),
  ])
  ..applyBookingRequests([
    BookingRequest(
      state: RequestState.waiting,
      requestedAt: exampleNow.subtract(const Duration(days: 2)),
      booking: const Booking(
        id: 'r0',
        date: '2026-11-23',
        startMinute: 990,
        endMinute: 1080,
        purpose: 'Robotics club practice',
        byId: 'uid-viewer',
        byName: 'Example Lecturer',
      ),
    ),
    BookingRequest(
      requestedAt: exampleNow.subtract(const Duration(minutes: 5)),
      state: RequestState.waiting,
      booking: const Booking(
        id: 'r1',
        date: '2026-11-23',
        startMinute: 960,
        endMinute: 1080,
        purpose: 'Final year project long endurance test',
        byId: 'uid-student',
        byName: 'Example Student',
      ),
    ),
  ])
  ..applyAttendance(const [
    AttendanceItem(
      id: 'a1',
      title: 'Computer Networks Laboratory',
      date: '2026-11-20',
      start: 840,
      end: 960,
    ),
  ])
  ..applyAlerts([
    exampleAlert(acknowledged: true, stage: AlertStage.checked),
    exampleAlert(id: 'old', stage: AlertStage.legacy),
  ]);

const _booked = Booking(
  id: 'b1',
  date: '2026-11-23',
  startMinute: 660,
  endMinute: 780,
  purpose: 'Final year project long endurance test',
  byId: 'uid-student',
  byName: 'Example Student',
);

/// A booking let go, one changed and three missed, as [role] sees them.
LabState exceptionsLab(UserRole role) {
  final now = DateTime.utc(2026, 11, 23, 3, 35);
  final records = <BookingRecord>[
    const BookingRecord(booking: _booked),
    const BookingRecord(
      booking: Booking(
        id: 'b2',
        date: '2026-11-23',
        startMinute: 840,
        endMinute: 900,
        purpose: 'Robotics club practice',
        byId: 'uid-student',
        byName: 'Example Student',
      ),
      changes: [
        BookingChange(
          kind: ChangeKind.moved,
          start: 840,
          end: 900,
          byName: 'Example Administrator',
          toName: 'Example Lecturer',
          reason: 'Urgent replacement class for the final year examination',
        ),
      ],
    ),
    for (final day in [17, 18, 19])
      BookingRecord(
        excusedBy: day == 17 && role.isAdmin ? 'Example Administrator' : null,
        booking: Booking(
          id: 'm$day',
          date: '2026-11-$day',
          startMinute: 600,
          endMinute: 720,
          purpose: 'Study',
          byId: 'uid-student',
          byName: 'Example Student',
        ),
      ),
  ];
  return exampleLab(
      role: role,
      clock: () => now,
      status: LabStatus(
        updatedAt: now,
        safety: const SafetyStatus(level: SafetyLevel.normal),
        temperatureC: 28.4,
        occupied: false,
      ),
    )
    ..applyBookings(const [_booked])
    ..applyBookingRecords(records)
    ..applyAttendance([
      for (final r in records)
        if (r.changes.isEmpty)
          AttendanceItem(
            id: r.booking.id,
            sessionId: r.booking.id,
            title: r.booking.purpose,
            date: r.booking.date,
            start: r.booking.startMinute,
            end: r.booking.endMinute,
            result: AttendanceResult.notArrived,
          ),
    ]);
}

LabState offlineLab() => exampleLab(
  role: UserRole.student,
  status: exampleStatus(at: exampleNow.subtract(const Duration(days: 3))),
);

LabState dangerLab({bool canCheck = false}) => exampleLab(
  role: UserRole.technician,
  status: exampleStatus(
    level: canCheck ? SafetyLevel.clear : SafetyLevel.confirmed,
    canCheck: canCheck,
    eventId: 'evt-2',
  ),
)..applyAlerts([exampleAlert(acknowledged: canCheck)]);

final screens = <String, (Widget, LabState Function())>{
  'sign-in': (const LoginScreen(), busyLab),
  'shell': (const MainShell(), busyLab),
  'home': (const HomeScreen(), busyLab),
  'home offline': (const HomeScreen(), offlineLab),
  'alerts': (const AlertsScreen(), busyLab),
  'alerts offline': (const AlertsScreen(), offlineLab),
  'photo import review': (
    const PhotoImportReview(
      found: PhotoTimetable(
        [
          [
            'Wednesday',
            '14:00',
            '17:00',
            'Computer Networks Laboratory Practical',
            'Mr. Faizal bin Abdullah',
            'CN-2C',
          ],
          ['Funday', '9', '', '', '', ''],
        ],
        'The Friday column was partly out of the photo, so its classes may be missing.',
      ),
      room: 'Lab B03',
    ),
    busyLab,
  ),
  'danger': (const HomeScreen(), dangerLab),
  'danger, recovered': (const HomeScreen(), () => dangerLab(canCheck: true)),
  'schedule': (const TimetableScreen(), busyLab),
  'schedule, student': (const TimetableScreen(), offlineLab),
  'settings': (const MoreScreen(), busyLab),
  'devices': (const DevicesScreen(), busyLab),
  'device set-up': (const DeviceSetupScreen(), busyLab),
  'camera': (const CameraScreen(), busyLab),
  'health': (const HealthScreen(), busyLab),
  'history': (const HistoryScreen(), busyLab),
  'event report': (const AlertReportScreen(alertId: 'evt-2'), busyLab),
  'booking requests': (const BookingRequestsScreen(), busyLab),
  'schedule, not kept': (
    const TimetableScreen(),
    () => exceptionsLab(UserRole.student),
  ),
  'schedule, not kept, admin': (
    const TimetableScreen(),
    () => exceptionsLab(UserRole.administrator),
  ),
  'history, not kept': (
    const HistoryScreen(),
    () => exceptionsLab(UserRole.administrator),
  ),
  'cancel booking': (
    const Material(child: CancelBookingSheet(booking: _booked)),
    () => exceptionsLab(UserRole.administrator),
  ),
  'give to a lecturer': (
    const Material(child: GiveBookingSheet(booking: _booked)),
    () => exceptionsLab(UserRole.administrator),
  ),
  'people': (const PeopleScreen(), busyLab),
  'laboratory': (const LabSettingsScreen(), busyLab),
  'thresholds': (const AutomationSettingsScreen(), busyLab),
  'notifications': (const NotificationSettingsScreen(), busyLab),
  'notifications, filled': (
    const NotificationSettingsScreen(
      preview: NotifyList(email: {'uid-viewer'}, whatsapp: {}),
    ),
    busyLab,
  ),
  'demo': (const DemoScreen(), busyLab),
  'report a problem': (const ReportProblemScreen(), busyLab),
  'class form': (const Material(child: ClassFormSheet(weekday: 0)), busyLab),
};

void main() {
  for (final size in const [Size(360, 800), Size(412, 915)]) {
    for (final scale in [1.0, 1.6]) {
      for (final dark in [false, true]) {
        final at =
            '${size.width.toInt()}x${size.height.toInt()}, text $scale, '
            '${dark ? 'dark' : 'light'}';
        group(at, () {
          for (final MapEntry(key: name, value: (screen, make))
              in screens.entries) {
            testWidgets(name, (tester) async {
              tester.view.physicalSize = size;
              tester.view.devicePixelRatio = 1;
              addTearDown(tester.view.reset);

              await tester.pumpWidget(
                LabScope(
                  state: make(),
                  child: MaterialApp(
                    theme: dark ? AppTheme.dark() : AppTheme.light(),
                    home: screen,
                    builder: (context, child) => MediaQuery(
                      data: MediaQuery.of(context)
                          .copyWith(textScaler: TextScaler.linear(scale)),
                      child: child!,
                    ),
                  ),
                ),
              );
              await tester.pump();
              await tester.pump(const Duration(milliseconds: 500));

              // Down the whole page, to meet any overflow further on.
              final scrollable = find.byType(Scrollable).hitTestable();
              if (scrollable.evaluate().isNotEmpty) {
                for (var i = 0; i < 4; i++) {
                  await tester.drag(
                    scrollable.first,
                    const Offset(0, -700),
                    warnIfMissed: false,
                  );
                  await tester.pump(const Duration(milliseconds: 300));
                }
              }
              await tester.pumpWidget(const SizedBox());
            });
          }
        });
      }
    }
  }
}
