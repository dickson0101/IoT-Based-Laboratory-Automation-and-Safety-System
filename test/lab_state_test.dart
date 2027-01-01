import 'package:flutter_test/flutter_test.dart';
import 'package:lab_monitoring_system/data/lab_backend.dart';
import 'package:lab_monitoring_system/models/lab_models.dart';
import 'package:lab_monitoring_system/models/lab_records.dart';
import 'package:lab_monitoring_system/models/lab_status.dart';
import 'package:lab_monitoring_system/state/lab_state.dart';

import 'support/example_lab.dart';

void main() {
  late FakeBackend backend;
  setUp(() => backend = FakeBackend());

  group('No invented data', () {
    test('a fresh app knows nothing', () {
      final lab = LabState();
      expect(lab.status, isNull);
      expect(lab.me, isNull);
      expect(lab.devices, isEmpty);
      expect(lab.alerts, isEmpty);
      expect(lab.users, isEmpty);
      expect(lab.schedule, isEmpty);
      expect(lab.look, HomeLook.loading);
      expect(lab.isStaff, isFalse);
    });

    test('a board that never uploaded is not safe', () {
      final lab = LabState(clock: () => exampleNow)..applyNoStatus();
      expect(lab.look, HomeLook.attention);
      expect(lab.safety, isNull);
    });

    test('the program from before v2.1 is never called safe', () {
      final lab = exampleLab(status: exampleStatus(oldProgram: true));
      expect(lab.look, HomeLook.attention);
      expect(lab.attention.first.kind, AttentionKind.unknown);
    });
  });

  group('Old data decides nothing', () {
    test('offline after 60 seconds, not before', () {
      var now = exampleNow;
      final lab = exampleLab(
        clock: () => now,
        status: exampleStatus(at: exampleNow),
      );
      now = exampleNow.add(const Duration(seconds: 59));
      expect(lab.online, isTrue);
      now = exampleNow.add(const Duration(seconds: 61));
      expect(lab.online, isFalse);
      expect(lab.attention.first.kind, AttentionKind.offline);
    });

    test('in demo mode offline after 20 seconds, but not during an alarm', () {
      var now = exampleNow;
      final lab = exampleLab(
        clock: () => now,
        status: exampleStatus(
          at: exampleNow,
          demo: const DemoStatus(active: true),
        ),
      );
      now = exampleNow.add(const Duration(seconds: 20));
      expect(lab.online, isTrue);
      now = exampleNow.add(const Duration(seconds: 21));
      expect(lab.online, isFalse);
      expect(lab.attention.first.kind, AttentionKind.offline);

      final alarm = exampleLab(
        clock: () => now,
        status: exampleStatus(
          at: exampleNow,
          level: SafetyLevel.confirmed,
          demo: const DemoStatus(active: true),
        ),
      );
      now = exampleNow.add(const Duration(seconds: 59));
      expect(alarm.online, isTrue);
      now = exampleNow.add(const Duration(seconds: 61));
      expect(alarm.online, isFalse);
    });

    test('a stale alarm is not a current one, but is not safe either', () {
      final lab = exampleLab(
        status: exampleStatus(
          at: exampleNow.subtract(const Duration(days: 2)),
          level: SafetyLevel.confirmed,
          eventId: 'evt-2',
        ),
      );
      expect(lab.safety, isNull);
      expect(lab.look, HomeLook.attention);
      expect(lab.attention.first.title, contains('21 Nov'));
      expect(lab.attention.first.detail, contains('alarm was active'));
    });

    test('a phone with a wrong clock sees the board once it uploads again', () {
      final boardTime = exampleNow.subtract(const Duration(minutes: 5));
      final lab = exampleLab(status: exampleStatus(at: boardTime));
      expect(lab.online, isFalse);
      lab.applyStatus(
        exampleStatus(at: boardTime.add(const Duration(seconds: 15))),
      );
      expect(lab.online, isTrue);
    });

    test('a cached copy does not count as a new upload', () {
      final old = exampleNow.subtract(const Duration(hours: 3));
      final lab = exampleLab(status: exampleStatus(at: old));
      lab.applyStatus(
        exampleStatus(at: old.add(const Duration(minutes: 1))),
        fromCache: true,
      );
      expect(lab.online, isFalse);
    });

    test('nothing is sent to an offline board', () async {
      final lab = exampleLab(
        backend: backend,
        status: exampleStatus(
          at: exampleNow.subtract(const Duration(minutes: 3)),
        ),
      );
      expect(await lab.switchSlot(1, on: false), isNotNull);
      expect(backend.writes, isEmpty);
    });
  });

  group('The board decides', () {
    test('readings never write anything', () {
      final lab = exampleLab(backend: backend);
      lab.applyStatus(exampleStatus(level: SafetyLevel.confirmed));
      lab.applyStatus(exampleStatus(temperature: 50));
      lab.applyStatus(exampleStatus());
      lab.tick();
      expect(backend.writes, isEmpty);
      expect(lab.alerts, isEmpty);
    });

    test('a hot reading alone is not an alarm', () {
      final lab = exampleLab(status: exampleStatus(temperature: 50));
      expect(lab.look, HomeLook.normal);
    });

    test('an ordinary Malaysian room is calm', () {
      final lab = exampleLab(status: exampleStatus(temperature: 30));
      expect(lab.look, HomeLook.normal);
      expect(lab.attention, isEmpty);
    });

    test('confirmed and clear are both the danger page', () {
      for (final level in [SafetyLevel.confirmed, SafetyLevel.clear]) {
        final lab = exampleLab(status: exampleStatus(level: level));
        expect(lab.look, HomeLook.danger);
      }
    });

    test('suspected, warm-up, fault and a silent sensor are yellow', () {
      for (final status in [
        exampleStatus(level: SafetyLevel.suspected),
        exampleStatus(warmingUp: true),
        exampleStatus(fault: true),
        exampleStatus(temperature: null),
      ]) {
        expect(exampleLab(status: status).look, HomeLook.attention);
      }
    });

    test('a fault does not cancel an alarm', () {
      final lab = exampleLab(
        status: exampleStatus(level: SafetyLevel.confirmed, fault: true),
      );
      expect(lab.look, HomeLook.danger);
    });

    // 2026-11-27: a repair waiting is listed, but the lab still reads Safe;
    // "Check needed" is only for what is wrong with the room right now.
    test('something to repair is listed until fixed, the lab stays safe', () {
      final lab = exampleLab();
      HealthItem item({required bool open}) => HealthItem(
        id: 'h1',
        fromBoard: false,
        location: 'Rear bench',
        note: 'Loose socket',
        open: open,
        createdAt: exampleNow,
      );
      lab.applyHealth([item(open: true)]);
      expect(lab.look, HomeLook.normal);
      expect(lab.attention.single.kind, AttentionKind.health);
      expect(lab.urgent, isEmpty);
      lab.applyHealth([item(open: false)]);
      expect(lab.look, HomeLook.normal);
      expect(lab.attention, isEmpty);
    });
  });

  group('Alarms', () {
    test('an unresolved old record does not block a new event', () {
      final lab = exampleLab(
        status: exampleStatus(level: SafetyLevel.confirmed, eventId: 'evt-2'),
      );
      lab.applyAlerts([
        exampleAlert(
          id: 'smoke-202611081542',
          stage: AlertStage.legacy,
          at: exampleNow.subtract(const Duration(days: 15)),
        ),
        exampleAlert(),
      ]);
      expect(lab.look, HomeLook.danger);
      expect(lab.currentAlert!.id, 'evt-2');
    });

    test('old records alone raise nothing', () {
      final lab = exampleLab()
        ..applyAlerts([exampleAlert(stage: AlertStage.legacy)]);
      expect(lab.look, HomeLook.normal);
      expect(lab.currentAlert, isNull);
    });

    test('there is nothing to close without an alarm', () async {
      final lab = exampleLab(
        role: UserRole.technician,
        backend: backend,
        status: exampleStatus(level: SafetyLevel.suspected, eventId: 'evt-2'),
      );
      expect(await lab.checkRoom(CheckOutcome.test), isNotNull);
      expect(backend.writes, isEmpty);
    });

    // Supervisor's review, 2026-12-19: no waiting for the gas to fall.
    test(
      'a technician closes while the gas is still high: what, how, who',
      () async {
        final lab = exampleLab(
          role: UserRole.technician,
          backend: backend,
          status: exampleStatus(
            level: SafetyLevel.confirmed,
            canCheck: true,
            eventId: 'evt-2',
          ),
        );
        expect(await lab.checkRoom(CheckOutcome.falseAlarm), isNull);
        final (what, value) = backend.writes.single;
        expect(what, 'command:roomCheck');
        final fields = value! as Map<String, Object?>;
        expect(fields['eventId'], 'evt-2');
        expect(fields['outcome'], 'false');
        expect(fields.containsKey('how'), isFalse); // no longer asked
        expect(fields['byName'], 'Example Technician');
      },
    );

    test('a technician raises a Medium alarm to High', () async {
      final lab = exampleLab(
        role: UserRole.technician,
        backend: backend,
        status: exampleStatus(
          level: SafetyLevel.confirmed,
          gas: GasLevel.medium,
          canCheck: true,
          canRaise: true,
          eventId: 'evt-2',
        ),
      );
      expect(await lab.raiseHigh(), isNull);
      final (what, value) = backend.writes.single;
      expect(what, 'command:raiseHigh');
      final fields = value! as Map<String, Object?>;
      expect(fields['eventId'], 'evt-2');
      expect(fields.containsKey('how'), isFalse);
      expect(fields['byName'], 'Example Technician');
    });

    test('High already: nothing to raise', () async {
      final lab = exampleLab(
        role: UserRole.technician,
        backend: backend,
        status: exampleStatus(level: SafetyLevel.confirmed, eventId: 'evt-2'),
      );
      expect(await lab.raiseHigh(), isNotNull);
      expect(backend.writes, isEmpty);
    });

    test('Low is shown and nobody is told', () {
      final lab = exampleLab(
        status: exampleStatus(level: SafetyLevel.suspected),
      );
      expect(lab.safety!.gas, GasLevel.low);
      expect(lab.safety!.isAlarm, isFalse);
      final item = lab.attention.firstWhere(
        (a) => a.kind == AttentionKind.suspected,
      );
      expect(item.title, 'Gas: Low');
    });

    test(
      'closed while still high is no alarm: Home is yellow and says who',
      () {
        final lab = exampleLab(
          status: exampleStatus(
            level: SafetyLevel.paused,
            pausedBy: 'Tom Tech',
          ),
        );
        expect(lab.safety!.isAlarm, isFalse);
        expect(lab.look, HomeLook.attention);
        final item = lab.attention.firstWhere(
          (a) => a.kind == AttentionKind.paused,
        );
        expect(item.title, 'Alarm closed by Tom Tech, still watching');
        expect(item.detail, contains('normal again'));
      },
    );

    test('the board says the level, and who closed it', () {
      final status = LabStatus.fromMap({
        'schema': 2,
        'safety': {
          'state': 'confirmed',
          'level': 'medium',
          'canCheck': true,
          'canRaise': true,
        },
      }, toDate: (v) => v is DateTime ? v : null);
      expect(status.safety!.gas, GasLevel.medium);
      expect(status.safety!.canRaise, isTrue);
      expect(status.safety!.isHigh, isFalse);
      final watching = LabStatus.fromMap({
        'schema': 2,
        'safety': {'state': 'paused', 'level': 'none', 'pausedBy': 'Tom Tech'},
      }, toDate: (v) => v is DateTime ? v : null);
      expect(watching.safety!.level, SafetyLevel.paused);
      expect(watching.safety!.pausedBy, 'Tom Tech');
    });

    test('a board from before the levels: every alarm counts as High', () {
      final status = LabStatus.fromMap({
        'schema': 2,
        'safety': {'state': 'confirmed'},
      }, toDate: (v) => v is DateTime ? v : null);
      expect(status.safety!.gas, GasLevel.high);
    });

    test('only the first technician takes an alarm', () async {
      final lab = exampleLab(role: UserRole.technician, backend: backend);
      expect(
        await lab.acknowledge(exampleAlert(acknowledged: true)),
        isNotNull,
      );
      expect(backend.writes, isEmpty);
      expect(await lab.acknowledge(exampleAlert()), isNull);
      expect(backend.writes.single.$1, 'acknowledge');
    });

    test('response time is worked out from the records', () {
      expect(
        exampleAlert(acknowledged: true).responseTime,
        const Duration(seconds: 90),
      );
    });
  });

  group('Requests', () {
    test('a switch waits for the board, then follows its answer', () async {
      final lab = exampleLab(backend: backend);
      expect(await lab.switchSlot(2, on: false), isNull);

      final (what, value) = backend.writes.single;
      expect(what, 'command:slot2');
      final fields = value! as Map<String, Object?>;
      expect(fields['mode'], 'manual');
      expect(fields['on'], false);
      // The app does not pretend it has switched.
      expect(lab.status!.slots[2]!.on, isTrue);
      expect(lab.commandState('slot2'), CommandState.waiting);

      lab.applyStatus(
        exampleStatus(
          lastCommands: {
            'slot2': CommandResult(
              id: fields['id']! as String,
              accepted: false,
            ),
          },
        ),
      );
      expect(lab.commandState('slot2'), CommandState.refused);
    });

    test('an answer to an earlier request is not this answer', () async {
      final lab = exampleLab(backend: backend);
      await lab.switchSlot(2, on: false);
      lab.applyStatus(
        exampleStatus(
          lastCommands: {
            'slot2': const CommandResult(id: 'earlier', accepted: true),
          },
        ),
      );
      expect(lab.commandState('slot2'), CommandState.waiting);
    });

    test('no answer in 30 seconds says so', () async {
      var now = exampleNow;
      final lab = exampleLab(backend: backend, clock: () => now);
      await lab.switchSlot(2, on: false);
      now = exampleNow.add(const Duration(seconds: 31));
      expect(lab.commandState('slot2'), CommandState.noAnswer);
    });

    test('a failed save is reported and not left waiting', () async {
      backend.failure = const SaveFailure('No internet connection.');
      final lab = exampleLab(backend: backend);
      expect(await lab.setAllAutomatic(), 'No internet connection.');
      expect(lab.commandState('allAuto'), CommandState.none);
    });

    test('two requests never share an id', () async {
      final lab = exampleLab(backend: backend);
      await lab.switchSlot(1, on: false);
      await lab.switchSlot(1, on: true);
      final ids = {
        for (final (_, value) in backend.writes)
          (value! as Map<String, Object?>)['id'],
      };
      expect(ids, hasLength(2));
    });
  });

  group('Roles match the database rules', () {
    for (final role in UserRole.values) {
      test(role.label, () async {
        final staff = role.isStaff;
        final admin = role.isAdmin;
        final lab = exampleLab(
          role: role,
          backend: backend,
          status: exampleStatus(
            level: SafetyLevel.clear,
            canCheck: true,
            eventId: 'evt-2',
          ),
        );
        Future<void> check(
          String what,
          Future<String?> act,
          bool allowed,
        ) async {
          expect(await act == null, allowed, reason: '${role.label}: $what');
        }

        await check('switch', lab.switchSlot(1, on: false), staff);
        await check('automatic', lab.setSlotAutomatic(1), staff);
        await check('all automatic', lab.setAllAutomatic(), staff);
        // Only a technician answers an alarm.
        await check(
          'room check',
          lab.checkRoom(CheckOutcome.real),
          role == UserRole.technician,
        );
        await check(
          'acknowledge',
          lab.acknowledge(exampleAlert()),
          role == UserRole.technician,
        );
        await check(
          'report',
          lab.saveReport(exampleAlert(), 'ok'),
          role != UserRole.student,
        );
        await check('timetable', lab.removeClass(0, 'class-1'), staff);
        await check(
          'fixed',
          lab.markFixed(
            HealthItem(
              id: 'h',
              fromBoard: true,
              location: 'MQ-2',
              note: 'fault',
              open: true,
              createdAt: exampleNow,
            ),
          ),
          // Technicians repair; lecturers and students only report.
          admin || role == UserRole.technician,
        );
        await check(
          'delete a record',
          lab.deleteProblem(
            HealthItem(
              id: 'h',
              fromBoard: true,
              location: 'Front light',
              note: 'wrong',
              open: true,
              createdAt: exampleNow,
            ),
          ),
          admin,
        );
        await check('demo', lab.setDemo(on: true), admin);
        await check('settings', lab.saveSettings(lab.settings), admin);
        await check('device', lab.saveDevice(lab.devices.first), admin);
        await check(
          'cancel',
          lab.cancelBooking(lab.bookings.first, reason: 'Repairs'),
          // The example booking is the student's own, and has not started.
          admin || role == UserRole.student,
        );
        await check(
          'person',
          lab.saveUser(person(UserRole.student).copyWith(name: 'New')),
          admin,
        );
        // One booking at a time: the example one is let go first.
        lab.applyBookings(const []);
        await check(
          'book',
          lab.book(
            day: lab.labNow,
            start: 11 * 60,
            end: 12 * 60,
            purpose: 'Study',
          ),
          true,
        );
        await check(
          'problem',
          lab.reportProblem(location: 'Bench', note: 'Loose socket'),
          true,
        );
      });
    }

    test('an administrator cannot drop their own role or account', () async {
      final lab = exampleLab(backend: backend);
      final me = lab.me!;
      expect(
        await lab.saveUser(me.copyWith(role: UserRole.student)),
        isNotNull,
      );
      expect(await lab.removeUser(me), isNotNull);
      expect(backend.writes, isEmpty);
    });

    test('signing out leaves nothing for the next person', () {
      final lab = exampleLab()..applyAlerts([exampleAlert()]);
      lab.clear();
      expect(lab.me, isNull);
      expect(lab.status, isNull);
      expect(lab.alerts, isEmpty);
      expect(lab.users, isEmpty);
      expect(lab.bookings, isEmpty);
      expect(lab.isStaff, isFalse);
    });

    test('a removed profile leaves no data on screen', () {
      final lab = exampleLab()..applyAccount(AccountState.noProfile);
      expect(lab.status, isNull);
      expect(lab.me, isNull);
    });
  });

  group('Devices', () {
    test('the standard four come from what the board reports', () {
      final lab = exampleLab();
      expect(
        [for (final d in lab.devices) d.name],
        ['Main', 'Front', 'Rear', 'Cooling'],
      );
      expect(lab.freeSlots, [5]);
    });

    test('renaming the first one stores the other three too', () async {
      final lab = exampleLab(backend: backend);
      await lab.saveDevice(lab.devices.first.copyWith(name: 'Centre'));
      final saved = backend.writes.single.$2! as List<EquipmentItem>;
      expect(saved, hasLength(4));
      expect(saved.map((d) => d.name), contains('Centre'));
    });

    test('two devices cannot share an output', () async {
      final lab = exampleLab(backend: backend);
      final error = await lab.saveDevice(
        const EquipmentItem(
          id: 'new',
          name: 'Extra',
          kind: DeviceKind.light,
          slot: 1,
        ),
      );
      expect(error, isNotNull);
      expect(backend.writes, isEmpty);
    });
  });

  group('Timetable', () {
    const added = ScheduleEntry(
      id: 'class-9',
      subject: 'Robotics',
      startTime: '8:00 AM',
      endTime: '9:00 AM',
      lecturer: '',
      room: 'B-03',
    );

    test('an edit is applied to what is stored, not to this copy', () async {
      const someoneElses = ScheduleEntry(
        id: 'class-7',
        subject: 'Databases',
        startTime: '4:00 PM',
        endTime: '5:00 PM',
        lecturer: '',
        room: 'B-03',
      );
      backend.storedWeek = {
        0: [someoneElses],
      };
      final lab = exampleLab(backend: backend);
      await lab.putClass(0, added);
      expect(
        [for (final e in backend.storedWeek[0]!) e.id],
        ['class-9', 'class-7'],
      );
    });

    test('importing can add or replace', () async {
      backend.storedWeek = {
        1: [added],
      };
      final lab = exampleLab(backend: backend);
      await lab.importClasses({
        2: [added],
      }, replace: false);
      expect(backend.storedWeek[1], hasLength(1));
      expect(backend.storedWeek[2], hasLength(1));
      await lab.importClasses({
        3: [added],
      }, replace: true);
      expect(backend.storedWeek.keys, [3]);
    });
  });
}
