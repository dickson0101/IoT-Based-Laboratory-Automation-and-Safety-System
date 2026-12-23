// Opens every screen at the two target phone sizes, at normal and large
// text, in light and dark. A render overflow fails the test by itself.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:lab_monitoring_system/models/booking.dart';
import 'package:lab_monitoring_system/models/lab_models.dart';
import 'package:lab_monitoring_system/models/lab_records.dart';
import 'package:lab_monitoring_system/models/lab_status.dart';
import 'package:lab_monitoring_system/models/semester.dart';
import 'package:lab_monitoring_system/logic/report.dart';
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
import 'package:lab_monitoring_system/screens/home_screen.dart';
import 'package:lab_monitoring_system/screens/lab_settings_screen.dart';
import 'package:lab_monitoring_system/screens/login_screen.dart';
import 'package:lab_monitoring_system/screens/main_shell.dart';
import 'package:lab_monitoring_system/screens/more_screen.dart';
import 'package:lab_monitoring_system/screens/notification_settings_screen.dart';
import 'package:lab_monitoring_system/screens/photo_import_screen.dart';
import 'package:lab_monitoring_system/screens/people_screen.dart';
import 'package:lab_monitoring_system/screens/report_problem_screen.dart';
import 'package:lab_monitoring_system/screens/report_screen.dart';
import 'package:lab_monitoring_system/screens/semesters_screen.dart';
import 'package:lab_monitoring_system/screens/timetable_screen.dart';
import 'package:lab_monitoring_system/screens/holidays_screen.dart';
import 'package:lab_monitoring_system/screens/profile_screen.dart';
import 'package:lab_monitoring_system/state/lab_state.dart';
import 'package:lab_monitoring_system/theme/app_theme.dart';

import 'support/example_lab.dart';

const _sem1 = Semester(
  id: 's1',
  name: 'Semester 1, 2026/27 (Software Engineering)',
  from: '2026-09-01',
  to: '2026-12-20',
);

LabState semesterLab() => busyLab()
  ..applySemesters([
    _sem1.copyWith(week: busyLab().schedule),
    const Semester(
      id: 's2',
      name: 'Semester 2, 2026/27',
      from: '2027-01-04',
      to: '2027-05-01',
    ),
  ]);

/// The day shown is in no semester.
LabState betweenLab() => busyLab()
  ..applySemesters(const [
    Semester(
      id: 's2',
      name: 'Semester 2',
      from: '2027-01-04',
      to: '2027-05-01',
    ),
  ]);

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

/// Bookings changed and kept, as [role] sees them.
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
    ..applyBookingRecords(records);
}

LabState offlineLab() => exampleLab(
  role: UserRole.student,
  status: exampleStatus(at: exampleNow.subtract(const Duration(days: 3))),
);

/// [canCheck]: the readings are back (clear); otherwise a Medium alarm a
/// technician may still raise to High. Seen by a technician, who has the
/// most on the screen.
LabState dangerLab({bool canCheck = false}) => exampleLab(
  role: UserRole.technician,
  status: exampleStatus(
    level: canCheck ? SafetyLevel.clear : SafetyLevel.confirmed,
    gas: canCheck ? null : GasLevel.medium,
    canCheck: true,
    canRaise: !canCheck,
    eventId: 'evt-2',
  ),
)..applyAlerts([exampleAlert(acknowledged: canCheck)]);

LabState pausedLab() => exampleLab(
  status: exampleStatus(
    level: SafetyLevel.paused,
    pausedBy: 'Example Technician',
  ),
);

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
  'gas alarm paused': (const HomeScreen(), pausedLab),
  'schedule': (const TimetableScreen(), busyLab),
  'schedule, student': (const TimetableScreen(), offlineLab),
  'settings': (const MoreScreen(), busyLab),
  'devices': (const DevicesScreen(), busyLab),
  'device set-up': (const DeviceSetupScreen(), busyLab),
  'camera': (const CameraScreen(), busyLab),
  'health': (const HealthScreen(), busyLab),
  'report, a day with every reading': (
    ReportScreen(
      preview: reportFromReadings(
        ReportPeriod.day,
        'Mon 23 Nov 2026',
        exampleReadings(DateTime.utc(2026, 11, 23)),
        const [],
        lightSlots: const {1},
        coolingSlots: const {3},
        spanMinutes: 1440,
      ),
      previewReadings: exampleReadings(DateTime.utc(2026, 11, 23)),
    ),
    busyLab,
  ),
  'report, a week': (
    ReportScreen(
      preview: reportFromDays(
        ReportPeriod.week,
        DateTime.utc(2026, 11, 23),
        exampleDayStats('2026-11-23', '2026-11-30', DateTime.utc(2026, 11, 26)),
        exampleDayStats('2026-11-16', '2026-11-23', DateTime.utc(2026, 11, 26)),
        DateTime.utc(2026, 11, 26),
      ),
    ),
    busyLab,
  ),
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
  'cancel booking': (
    const Material(child: CancelBookingSheet(booking: _booked)),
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
  'my profile': (const ProfileScreen(), busyLab),
  'closed days': (const HolidaysScreen(), busyLab),
  'report a problem': (const ReportProblemScreen(), busyLab),
  'class form': (const Material(child: ClassFormSheet(weekday: 0)), busyLab),
  'semesters': (const SemestersScreen(), semesterLab),
  'semester form': (
    Material(child: SemesterFormSheet(existing: _sem1)),
    semesterLab,
  ),
  'schedule between semesters': (const TimetableScreen(), betweenLab),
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
