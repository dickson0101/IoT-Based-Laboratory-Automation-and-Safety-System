// Tests for the board's decisions, run on a computer: see run_tests.bat.
#include <math.h>
#include <stdio.h>

#include "../../lib/lab_core/src/lab_automation.h"
#include "../../lib/lab_core/src/lab_dht.h"
#include "../../lib/lab_core/src/lab_monitor.h"
#include "../../lib/lab_core/src/lab_safety.h"
#include "../../lib/lab_core/src/lab_schedule.h"

using namespace lab;

static int checks = 0, failures = 0, tests = 0;
static const char *current = "";

#define CHECK(condition)                                                      \
  do {                                                                        \
    checks++;                                                                 \
    if (!(condition)) {                                                       \
      failures++;                                                             \
      if (failures < 40) printf("FAIL %s line %d: %s\n", current, __LINE__, #condition); \
    }                                                                         \
  } while (0)

#define RUN(test)     \
  do {                \
    current = #test;  \
    tests++;          \
    test();           \
  } while (0)

// Feeds one reading a second and collects the events.
struct Air {
  Safety safety;
  uint32_t now;
  explicit Air(uint32_t start = 0) : now(start) { safety.begin(start); }
  uint16_t feed(int seconds, int mv, float temp = 25.0f) {
    uint16_t events = 0;
    for (int i = 0; i < seconds; i++) {
      now += 1000;
      events |= safety.update(now, mv, temp);
    }
    return events;
  }
  void warm() { feed(180, 550); }
  void alarm() { warm(); feed(36, 1000); }  // Medium: above 900, under 1200
  void highAlarm() { warm(); feed(36, 2500); }
};

// --- Safety -----------------------------------------------------------------

static void warmupIgnoresSmoke() {
  Air a;
  CHECK(a.feed(170, 2600) == 0);
  CHECK(a.safety.warmingUp());
}

// A sensor that was off for long reads far too high and falls slowly.
static void coldSensorRaisesNothing() {
  Air a;
  uint16_t e = 0;
  int mv = 2490;
  while (mv > 600) {  // 90 mV a minute: about 21 minutes
    e |= a.feed(20, mv);
    mv -= 30;
  }
  CHECK(e == kEventNone);
  CHECK(a.safety.state() == SafetyState::Normal);
  CHECK(a.feed(35, 550) == kEventNone);
  CHECK(!a.safety.warmingUp());
  CHECK(a.feed(36, 2500) & kEventEscalated);  // ready, so real gas is told
}

static void jumpingSensorRaisesNothingAtFirst() {
  Air a;
  uint16_t e = 0;
  for (int i = 0; i < 40; i++) e |= a.feed(6, 500) | a.feed(6, i % 2 ? 1700 : 1400);
  CHECK(e == kEventNone && a.safety.warmingUp());  // 8 minutes
  for (int i = 0; i < 30; i++) e |= a.feed(6, 500) | a.feed(6, 1500);
  CHECK(!a.safety.warmingUp() && (e & kEventConfirmed));  // 10 at most
}

static void gasDuringWarmupIsTold() {
  Air steady;  // there before the board started
  steady.feed(179, 2500);
  CHECK(steady.feed(40, 2500) & kEventEscalated);
  Air clean;  // starts while the sensor warms up
  clean.feed(100, 400);
  CHECK(clean.feed(170, 2500) & kEventEscalated);
  Air cold;  // starts while a cold sensor is still falling
  for (int mv = 2000; mv > 1400; mv -= 30) cold.feed(20, mv);
  CHECK(cold.safety.warmingUp());
  CHECK(cold.feed(160, 2600) & kEventEscalated);
}

static void warmupEndsAtLast() {
  Air a;  // falls for ever: believed after 30 minutes
  int mv = 5000;
  for (int i = 0; i < 89; i++, mv -= 20) CHECK(a.feed(20, mv) == kEventNone);
  CHECK(a.safety.warmingUp());
  CHECK(a.feed(60, mv) & kEventConfirmed);
}

static void warmupStillSeesHeat() {
  Air a;
  CHECK(a.feed(11, 550, 46) & kEventConfirmed);
  CHECK(a.safety.causes() == kCauseHeat);
}

static void shortPuffIsNothing() {
  Air a;
  a.warm();
  CHECK(a.feed(4, 1500) == 0);
  CHECK(a.feed(10, 550) == 0);
  CHECK(a.safety.state() == SafetyState::Normal);
}

static void t6SuspectedAfterFiveSeconds() {
  Air a;
  a.warm();
  CHECK(a.feed(5, 800) == 0);
  CHECK(a.feed(1, 800) == kEventSuspected);
  CHECK(!a.safety.alarmActive());
}

// 2026-12-22: the level follows the strength of the gas.
static void strongGasSkipsLow() {
  Air a;
  a.warm();
  CHECK(a.feed(5, 2500) == 0);
  CHECK(a.feed(1, 2500) == kEventConfirmed);
  CHECK(a.safety.level() == GasLevel::Medium);
}

static void strongGasIsHighAfterThirtySeconds() {
  Air a;
  a.warm();
  a.feed(6, 1300);
  CHECK(a.feed(24, 1300) == 0);
  CHECK(a.feed(1, 1300) == kEventEscalated);
  CHECK(a.safety.level() == GasLevel::High);
}

static void aDipStartsTheThirtySecondsAgain() {
  Air a;
  a.warm();
  a.feed(25, 1300);
  a.feed(1, 1000);
  CHECK(!(a.feed(30, 1300) & kEventEscalated));
  CHECK(a.feed(1, 1300) & kEventEscalated);
}

static void demoHighAfterFiveSeconds() {
  Air a;
  a.warm();
  uint16_t events = 0;
  for (int i = 0; i < 5; i++) events |= a.safety.update(a.now += 1000, 1300, 25, 5000);
  CHECK(events == 0);
  events = a.safety.update(a.now += 1000, 1300, 25, 5000);
  CHECK(events == (kEventConfirmed | kEventEscalated));
  CHECK(a.safety.level() == GasLevel::High);
}

// Exactly at a level still belongs to the one below it.
static void eachLevelStartsAboveItsNumber() {
  const int mv[] = {700, 701, 900, 901, 1200, 1201};
  const GasLevel level[] = {GasLevel::None, GasLevel::Low,    GasLevel::Low,
                            GasLevel::Medium, GasLevel::Medium, GasLevel::High};
  for (int i = 0; i < 6; i++) {
    Air a;
    a.warm();
    a.feed(60, mv[i]);
    CHECK(a.safety.level() == level[i]);
  }
}

static void suspicionDismissesItself() {
  Air a;
  a.warm();
  a.feed(6, 800);
  CHECK(a.feed(30, 700) == 0);
  CHECK(a.feed(1, 700) == kEventDismissed);
  CHECK(a.safety.state() == SafetyState::Normal);
}

static void lowStaysLow() {
  Air a;
  a.warm();
  CHECK(a.feed(6, 850) == kEventSuspected);
  CHECK(a.feed(3600, 850) == 0);
  CHECK(a.safety.level() == GasLevel::Low);
}

static void deadSensorDoesNotDismiss() {
  Air a;
  a.warm();
  a.feed(6, 800);
  CHECK(!(a.feed(90, 20) & kEventDismissed));
  CHECK(a.safety.state() == SafetyState::Suspected);
}

static void deadSensorDoesNotClearAnAlarm() {
  Air a;
  a.alarm();
  const uint16_t e = a.feed(120, 20);
  CHECK(e & kEventFaultStarted);
  CHECK(!(e & kEventCleared));
  CHECK(a.safety.state() == SafetyState::Confirmed);
}

static void saturatedSensorIsAlarmAndFault() {
  Air a;
  a.warm();
  const uint16_t e = a.feed(40, 6000);
  CHECK(e & kEventConfirmed);
  CHECK(e & kEventFaultStarted);
}

static void faultEnds() {
  Air a;
  a.warm();
  CHECK(a.feed(11, 20) == kEventFaultStarted);
  CHECK(a.feed(11, 550) == kEventFaultEnded);
  CHECK(a.safety.state() == SafetyState::Normal);
}

static void heatNeedsTenSeconds() {
  Air a;
  a.warm();
  CHECK(a.feed(9, 550, 45) == 0);
  CHECK(a.feed(5, 550, 44) == 0);
  CHECK(a.feed(11, 550, 45) == (kEventConfirmed | kEventEscalated));  // heat is High
}

static void oneFailedTemperatureReadDoesNotRestart() {
  Air a;
  a.warm();
  a.feed(8, 550, 46);
  a.feed(1, 550, NAN);
  CHECK(a.feed(2, 550, 46) & kEventConfirmed);
}

static void heatClearsBelowForty() {
  Air a;
  a.warm();
  a.feed(11, 550, 46);
  CHECK(!(a.feed(120, 550, 41) & kEventCleared));
  CHECK(!(a.feed(120, 550, NAN) & kEventCleared));
  CHECK(a.feed(61, 550, 39) & kEventCleared);
}

// 2026-11-27: an administrator moves the two levels, within limits.
static void adminLevelsAreFollowed() {
  Air a;
  a.safety.setLevels({1500, 40});  // Low 1000, Medium 1200, High 1500
  a.warm();
  CHECK(a.feed(10, 1000) == 0);
  CHECK(a.feed(6, 1100) == kEventSuspected);
  CHECK(a.feed(6, 1300) == kEventConfirmed);
  CHECK(a.feed(60, 1500) == 0);
  CHECK(a.feed(31, 1600) == kEventEscalated);
  Air h;
  h.safety.setLevels({1500, 40});
  h.warm();
  CHECK(h.feed(11, 550, 41) == (kEventConfirmed | kEventEscalated));
  CHECK(!(h.feed(61, 550, 36) & kEventCleared));  // must cool below 35
  CHECK(h.feed(61, 550, 34) & kEventCleared);
}

static void levelsCannotSwitchAlarmsOff() {
  const AlarmLevels high = clampLevels({30000, 99});
  CHECK(high.gasHighMv == kGasHighMaxMv && high.heatC == kHeatLevelMaxC);
  const AlarmLevels low = clampLevels({0, 0});
  CHECK(low.gasHighMv == kGasHighMinMv && low.heatC == kHeatLevelMinC);
  Air a;
  a.safety.setLevels({30000, 99});
  a.warm();
  CHECK(a.feed(31, 4100) & kEventEscalated);  // 4000 mV is the highest level
  Air h;
  h.safety.setLevels({30000, 99});
  h.warm();
  CHECK(h.feed(11, 550, 51) & kEventConfirmed);
}

static void heatAlarmDoesNotNeedTheSmokeSensor() {
  Air a;
  a.warm();
  a.feed(11, 20, 46);
  CHECK(a.feed(61, 20, 30) & kEventCleared);
  CHECK(a.safety.canCheckRoom());
}

static void secondCauseMustClearToo() {
  Air a;
  a.alarm();
  CHECK(a.feed(11, 2500, 47) & kEventCauseAdded);
  CHECK(!(a.feed(120, 550, 42) & kEventCleared));
  CHECK(a.feed(61, 550, 30) & kEventCleared);
}

static void clearingTakesSixtySeconds() {
  Air a;
  a.highAlarm();
  CHECK(a.feed(60, 700) == 0);
  CHECK(a.feed(1, 700) == kEventCleared);
  CHECK(a.safety.alarmActive());
}

// 2026-12-19: a technician closes an alarm whenever he or she decides,
// without waiting for the gas to fall.
static void technicianClosesWhileStillHigh() {
  Air a;
  a.alarm();
  CHECK(a.safety.canCheckRoom());
  CHECK(a.safety.checkRoom() == (kEventChecked | kEventPaused));
  CHECK(!a.safety.alarmActive());
  CHECK(a.safety.state() == SafetyState::Paused);
}

static void technicianClosesOnceTheAirIsBack() {
  Air a;
  a.highAlarm();
  a.feed(61, 700);
  CHECK(a.safety.checkRoom() == kEventChecked);
  CHECK(a.safety.state() == SafetyState::Normal);
}

static void nothingToCloseWithoutAnAlarm() {
  Air a;
  a.warm();
  CHECK(!a.safety.canCheckRoom());
  CHECK(a.safety.checkRoom() == kEventNone);
  a.feed(6, 800);  // Low
  CHECK(a.safety.level() == GasLevel::Low);
  CHECK(a.safety.checkRoom() == kEventNone);
}

// --- Low, Medium and High -----------------------------------------------------

static void lowThenMediumThenHigh() {
  Air a;
  a.warm();
  CHECK(a.feed(20, 800) == kEventSuspected);
  CHECK(a.safety.level() == GasLevel::Low);
  CHECK(!a.safety.alarmActive());
  CHECK(a.feed(6, 1000) == kEventConfirmed);
  CHECK(a.safety.level() == GasLevel::Medium);
  CHECK(!a.safety.high());
  CHECK(a.feed(31, 1500) == kEventEscalated);
  CHECK(a.safety.level() == GasLevel::High);
}

static void unattendedMediumBecomesHigh() {
  Air a;
  a.warm();
  a.feed(6, 1000);
  CHECK(!(a.feed(9 * 60 + 50, 1000) & kEventEscalated));
  CHECK(a.feed(20, 1000) == kEventEscalated);
  CHECK(a.safety.high());
}

static void mediumClosesByItself() {
  Air a;
  a.alarm();
  CHECK(a.feed(60, 700) == 0);
  CHECK(a.feed(1, 700) == kEventDismissed);
  CHECK(a.safety.state() == SafetyState::Normal);
  CHECK(!a.safety.canCheckRoom());
  CHECK(a.feed(20 * 60, 700) == 0);
  CHECK(a.feed(6, 1000) == kEventConfirmed);  // gas again: a new alarm
}

static void mediumWaitsForAFullMinuteOfNormalAir() {
  Air a;
  a.alarm();
  a.feed(50, 700);
  a.feed(2, 800);  // Low again: the minute starts over
  CHECK(!(a.feed(60, 700) & kEventDismissed));
  CHECK(a.feed(1, 700) & kEventDismissed);
}

static void deadSensorDoesNotCloseMedium() {
  Air a;
  a.alarm();
  CHECK(!(a.feed(300, 20) & kEventDismissed));
  CHECK(a.safety.level() == GasLevel::Medium);
}

static void raisedToHighNeedsATechnician() {
  Air a;
  a.alarm();
  a.safety.escalate();
  CHECK(!(a.feed(24 * 3600, 600) & kEventDismissed));
  CHECK(a.safety.state() == SafetyState::Clear && a.safety.high());
  CHECK(a.safety.checkRoom() == kEventChecked);
}

static void mediumClosesAfterARestart() {
  Air a;
  a.alarm();
  Air b;
  b.safety.restore(a.safety.snapshot());
  CHECK(!(b.feed(179, 600) & kEventDismissed));  // still warming up
  CHECK(b.feed(75, 600) & kEventDismissed);
}

static void mediumClearedByTheOldProgramCloses() {
  Safety s;
  s.begin(0);
  s.restore({static_cast<uint8_t>(SafetyState::Clear), kCauseSmoke, 0, 0, -32768});
  uint16_t e = 0;
  for (uint32_t t = 1; t <= 245; t++) e |= s.update(t * 1000, 600, 25);
  CHECK((e & kEventDismissed) && s.state() == SafetyState::Normal);
}

static void heatMakesMediumHigh() {
  Air a;
  a.warm();
  a.feed(36, 1000);
  CHECK(a.feed(11, 1000, 46) & kEventEscalated);
  CHECK(a.safety.causes() == (kCauseSmoke | kCauseHeat));
}

static void technicianRaisesToHigh() {
  Air a;
  a.warm();
  CHECK(!a.safety.canEscalate());
  CHECK(a.safety.escalate() == kEventNone);
  a.feed(36, 1000);
  CHECK(a.safety.canEscalate());
  CHECK(a.safety.escalate() == kEventEscalated);
  CHECK(a.safety.level() == GasLevel::High);
  CHECK(!a.safety.canEscalate());
  CHECK(a.safety.escalate() == kEventNone);  // once
}

static void highSurvivesPowerCut() {
  Air a;
  a.warm();
  a.feed(36, 1000);
  a.safety.escalate();
  Air b;
  b.safety.restore(a.safety.snapshot());
  CHECK(b.safety.level() == GasLevel::High);
  Air c;
  c.warm();
  c.feed(36, 1000);
  Air d;
  d.safety.restore(c.safety.snapshot());
  CHECK(d.safety.level() == GasLevel::Medium);
}

static void neverNormalWithoutAPerson() {
  Air a;
  a.highAlarm();
  a.feed(24 * 3600, 550);
  CHECK(a.safety.state() == SafetyState::Clear);
}

static void relapse() {
  Air a;
  a.highAlarm();
  a.feed(61, 700);
  CHECK(a.feed(6, 1500) & kEventRelapsed);
  CHECK(a.safety.state() == SafetyState::Confirmed);
}

static void t7bAlarmSurvivesPowerCut() {
  Air a;
  a.highAlarm();
  Air b;
  b.safety.restore(a.safety.snapshot());
  CHECK(b.safety.state() == SafetyState::Confirmed);
  CHECK(!(b.feed(170, 550) & kEventCleared));
  CHECK(b.feed(75, 550) & kEventCleared);
}

static void restartDuringClearStaysOpen() {
  Air a;
  a.highAlarm();
  a.feed(61, 700);
  Air b;
  b.safety.restore(a.safety.snapshot());
  b.feed(10, 550);
  CHECK(b.safety.alarmActive());  // still open until a technician closes it
}

static void badSnapshotIsIgnored() {
  Safety s;
  SafetySnapshot saved = {9, 1};
  s.restore(saved);
  CHECK(s.state() == SafetyState::Normal);
}

static void t13NewEventAfterTheLast() {
  Air a;
  a.highAlarm();
  a.feed(61, 700);
  a.safety.checkRoom();
  CHECK(a.feed(36, 2500) & kEventConfirmed);
}

// --- Closed by a technician while the gas is still high ------------------------

static void closedGasStaysQuietWhileHigh() {
  Air a;
  a.highAlarm();
  CHECK(a.safety.high());
  a.safety.checkRoom();
  CHECK(a.feed(3600, 2500) == 0);
  CHECK(a.safety.state() == SafetyState::Paused);
  CHECK(a.safety.level() == GasLevel::None);
}

// A High alarm closed as its reading dipped is still the same gas.
static void closedHighGasMayDipAndReturn() {
  Air a;
  a.highAlarm();
  a.feed(1, 1100);
  a.safety.checkRoom();
  CHECK(a.feed(120, 2500) == 0);
}

static void closedGasWaitsForNormalAir() {
  Air a;
  a.alarm();
  a.safety.checkRoom();
  CHECK(a.feed(600, 1150) == 0);  // more, but not High
  CHECK(a.safety.state() == SafetyState::Paused);
  CHECK(a.feed(61, 700) == kEventPauseEnded);
  CHECK(a.feed(6, 1000) & kEventConfirmed);
  CHECK(a.safety.level() == GasLevel::Medium);
}

// 2026-12-22: closed at Medium, then the gas reaches High: a new alarm.
static void closedMediumThatReachesHighIsNew() {
  Air a;
  a.alarm();
  a.safety.checkRoom();
  CHECK(a.feed(30, 1500) == 0);
  CHECK(a.feed(1, 1500) == (kEventConfirmed | kEventEscalated));
  CHECK(a.safety.causes() == kCauseSmoke);
}

static void closedHeatStillSeesHighGas() {
  Air a;
  a.warm();
  a.feed(11, 550, 46);
  a.safety.checkRoom();
  CHECK(a.feed(31, 1500, 46) & kEventEscalated);
  CHECK(a.safety.causes() == kCauseSmoke);
}

static void closedGasStillSeesHeat() {
  Air a;
  a.alarm();
  a.safety.checkRoom();
  CHECK(a.feed(11, 1500, 46) & kEventConfirmed);
  CHECK(a.safety.causes() == kCauseHeat);
  CHECK(a.safety.level() == GasLevel::High);
}

static void closedHeatNeedsToGetHotter() {
  Air a;
  a.warm();
  a.feed(11, 550, 46);
  a.safety.checkRoom();
  CHECK(a.safety.state() == SafetyState::Paused);
  CHECK(a.feed(60, 550, 47) == 0);
  CHECK(a.feed(11, 550, 49.5f) & kEventConfirmed);
}

static void brokenSensorIsNotWorse() {
  Air a;
  a.alarm();
  a.safety.checkRoom();
  CHECK(!(a.feed(30, 6000) & kEventConfirmed));
}

static void watchEndsOnceTheAirIsNormal() {
  Air a;
  a.alarm();
  a.safety.checkRoom();
  CHECK(a.feed(60, 700) == 0);
  CHECK(a.feed(1, 700) == kEventPauseEnded);
  CHECK(a.safety.state() == SafetyState::Normal);
}

static void watchSurvivesPowerCut() {
  Air a;
  a.alarm();
  a.feed(3, 1100);
  a.safety.checkRoom();
  Air b;
  b.safety.restore(a.safety.snapshot());
  CHECK(b.safety.state() == SafetyState::Paused);
  CHECK(b.safety.pausedMv() == 1100);
  CHECK(!b.safety.alarmActive());
}

static void millisWrapDoesNotBreakTimers() {
  Air a(0xFFFFFFFFu - 182000u);
  a.warm();
  CHECK(a.feed(36, 2500) & kEventConfirmed);
  CHECK(a.feed(61, 600) & kEventCleared);
}

static void medianIgnoresSpikes() {
  Median5 m;
  CHECK(m.add(500) == 500);
  m.add(510);
  m.add(520);
  CHECK(m.add(4000) == 510);
  CHECK(m.add(4000) == 520);
  CHECK(m.add(4000) == 4000);
}

// The high-reading record follows the Low level an administrator set.
static bool readsAlmostLow(int highMv, int mv) {
  Air a;
  a.safety.setLevels({static_cast<int16_t>(highMv), 45});
  a.feed(180, 300);
  Monitor m;
  uint8_t began = 0;
  for (int i = 0; i < 31 * 60; i++) {
    a.feed(1, mv + i % 2);  // never quite still, so not "stuck"
    began |= m.update(a.now, 25, mv + i % 2, a.safety);
  }
  return began & (1 << static_cast<int>(Problem::SmokeHigh));
}

static void highReadingFollowsTheLowLevel() {
  CHECK(!readsAlmostLow(1800, 990));  // Low 1300: 990 is ordinary air
  CHECK(!readsAlmostLow(1800, 1240));
  CHECK(readsAlmostLow(1800, 1260));
  CHECK(!readsAlmostLow(1200, 600));  // Low 700
  CHECK(readsAlmostLow(1200, 680));
}

// --- Automation -------------------------------------------------------------

static Session session(const char *id, int start, int end, const char *title = "Networks") {
  Session s;
  memset(&s, 0, sizeof(s));
  strncpy(s.id, id, sizeof(s.id) - 1);
  strncpy(s.title, title, sizeof(s.title) - 1);
  s.start = static_cast<int16_t>(start);
  s.end = static_cast<int16_t>(end);
  return s;
}

struct Room {
  Automation rules;
  Session list[4];
  int count;
  uint32_t now;
  int32_t second;  // of the day; -1 without a clock
  int32_t day;
  bool occupied, alarm;
  int absences, arrivals;

  explicit Room(int startMinute)
      : count(0), now(100), second(startMinute < 0 ? -1 : startMinute * 60), day(20414),
        occupied(false), alarm(false), absences(0), arrivals(0) {}

  void add(const char *id, int start, int end) { list[count++] = session(id, start, end); }
  void book(const char *id, int start, int end) {
    add(id, start, end);
    list[count - 1].booking = true;
  }
  void tick() {
    AutomationInput in = AutomationInput();  // all zero: no demo mode
    in.nowSeconds = now;
    in.day = day;
    in.minute = static_cast<int16_t>(second < 0 ? -1 : second / 60);
    in.occupied = occupied;
    in.alarm = alarm;
    in.sessions = list;
    in.sessionCount = count;
    const Absence a = rules.tick(in);
    if (a.happened && a.arrived) arrivals++;
    if (a.happened && !a.arrived) absences++;
  }
  void run(int minutes) {
    for (int i = 0; i < minutes * 6; i++) {
      now += 10;
      if (second >= 0) {
        second += 10;
        if (second >= 86400) {
          second -= 86400;
          day++;
        }
      }
      tick();
    }
  }
  bool lights(bool on) const {
    for (int i = 0; i < 3; i++) {
      if (rules.on(i) != on) return false;
    }
    return true;
  }
  bool all(bool on) const {
    for (int i = 0; i < 4; i++) {
      if (rules.on(i) != on) return false;
    }
    return true;
  }
};

static void t1EmptyFifteenMinutesTurnsOff() {
  Room r(700);
  r.occupied = true;
  r.tick();
  CHECK(r.lights(true));
  r.occupied = false;
  r.run(14);
  CHECK(r.lights(true));
  r.run(1);
  CHECK(r.all(false));
}

// 2026-11-27: cooling follows classes and bookings only, not people.
static void coolingFollowsClassesNotPeople() {
  Room r(700);
  r.occupied = true;
  r.run(30);
  CHECK(r.lights(true) && !r.rules.on(3));
  CHECK(r.rules.reason(3) == Reason::NoClass);
  CHECK(strcmp(reasonName(Reason::NoClass), "noClass") == 0);

  Room c(700);
  c.add("a", 690, 780);
  c.occupied = true;
  c.tick();
  CHECK(c.all(true));
  CHECK(c.rules.reason(3) == Reason::Timetable);
  c.occupied = false;
  c.run(100);  // after the class, with nobody in
  CHECK(c.all(false));
  c.occupied = true;
  c.tick();  // someone comes back after the class: lights only
  CHECK(c.lights(true) && !c.rules.on(3));
}

static void coolingGoesWhenABookingIsLeft() {
  Room r(700);
  r.book("b", 690, 810);
  r.occupied = true;
  r.tick();
  CHECK(r.all(true));
  r.occupied = false;
  r.run(15);
  CHECK(r.all(false));
  CHECK(r.rules.reason(3) == Reason::Vacancy);
  r.occupied = true;
  r.tick();
  CHECK(r.all(true));
}

static void t2PreparedFifteenMinutesBefore() {
  Room r(584);
  r.add("a", 600, 720);
  r.tick();
  CHECK(r.all(false));
  r.run(1);
  // O4: cooling gets ready, the lights of an empty room do not.
  CHECK(r.rules.on(3) && r.lights(false));
  CHECK(r.rules.reason(3) == Reason::Timetable);
  r.run(15);  // the class starts and still nobody is there
  CHECK(r.rules.on(3) && r.lights(false));
}

static void lightsComeOnWhenSomeoneWalksInEarly() {
  Room r(590);
  r.add("a", 600, 720);
  r.tick();
  CHECK(r.lights(false));
  r.occupied = true;
  r.tick();
  CHECK(r.all(true));
}

static void lightsComeOnWhenTheClassArrives() {
  Room r(605);
  r.add("a", 600, 720);
  r.tick();
  CHECK(r.lights(false));
  r.occupied = true;
  r.tick();
  CHECK(r.all(true));
  CHECK(r.rules.reason(0) == Reason::Timetable);
}

static void steppingOutBeforeClassKeepsTheUsualWait() {
  Room r(570);
  r.add("a", 600, 720);
  r.occupied = true;
  r.tick();
  r.occupied = false;
  r.run(14);
  CHECK(r.lights(true));
  r.run(2);  // empty for over 15 minutes, with the class close
  CHECK(r.lights(false) && r.rules.on(3));
}

static void backToBackClassDoesNotGoDark() {
  Room r(640);
  r.add("a", 600, 660);
  r.add("b", 660, 720);
  r.occupied = true;
  r.tick();
  r.run(19);
  r.occupied = false;
  r.run(3);  // the groups change over
  CHECK(r.all(true));
}

static void lightsByHandInAnEmptyRoomBeforeClass() {
  Room r(590);
  r.add("a", 600, 720);
  r.tick();
  r.rules.setManual(0, true, r.now);
  r.run(5);
  CHECK(r.rules.on(0) && !r.rules.on(1));
}

static void anOffLightIsNotWaitingToSwitchOff() {
  Room r(700);
  r.tick();
  CHECK(r.lights(false));
  CHECK(r.rules.reason(0) == Reason::Vacancy);
}

// --- O6: bookings

static void bookingArrivalInFifteenMinutesIsNormal() {
  const int late[] = {0, 1, 10, 14};
  for (int minutes : late) {
    Room r(595);
    r.book("b", 600, 720);
    r.tick();
    r.run(5 + minutes);
    r.occupied = true;
    r.tick();
    r.run(20);
    CHECK(r.absences == 0 && r.arrivals == 0);
    CHECK(r.all(true));
  }
}

static void lateBookingIsNotANoShow() {
  const int late[] = {16, 18, 29, 31, 40, 110};
  for (int minutes : late) {
    Room r(595);
    r.book("b", 600, 720);
    r.tick();
    r.run(5 + minutes);
    CHECK(r.all(false));  // given up on after 15 minutes
    CHECK(r.absences == 1 && r.arrivals == 0);
    r.occupied = true;
    r.tick();
    CHECK(r.all(true));  // and straight back when they come
    CHECK(r.arrivals == 1);
    r.run(5);
    CHECK(r.absences == 1 && r.arrivals == 1);  // reported once
  }
}

static void bookingNobodyCame() {
  Room r(595);
  r.book("b", 600, 720);
  r.tick();
  r.run(124);
  CHECK(r.absences == 1 && r.arrivals == 0);
  CHECK(r.all(false));
}

static void leftBookingLetsGoAfterFifteenMinutes() {
  Room r(600);
  r.book("b", 600, 720);
  r.occupied = true;
  r.tick();
  r.run(2);
  r.occupied = false;
  r.run(14);
  CHECK(r.all(true));  // stepping out is fine
  r.run(1);
  CHECK(r.all(false));
  r.run(30);
  CHECK(r.all(false));
  r.occupied = true;
  r.tick();
  CHECK(r.all(true));  // still their booking
  CHECK(r.absences == 0 && r.arrivals == 0);
}

static void leftClassGoesOffUntilSomeoneReturns() {
  Room r(600);
  r.add("a", 600, 720);
  r.occupied = true;
  r.tick();
  r.occupied = false;
  r.run(14);
  CHECK(r.all(true));  // a short break changes nothing
  r.run(1);
  CHECK(r.all(false));
  CHECK(r.rules.reason(3) == Reason::Vacancy);
  r.run(30);
  CHECK(r.all(false));
  r.occupied = true;
  r.tick();
  CHECK(r.all(true));  // back in the same class: cooling as well
  CHECK(r.rules.reason(3) == Reason::Timetable);
  CHECK(r.absences == 0);
}

static void aShortReturnToClassStartsTheWaitAgain() {
  Room r(600);
  r.add("a", 600, 720);
  r.occupied = true;
  r.tick();
  r.occupied = false;
  r.run(14);
  r.occupied = true;
  r.tick();
  r.occupied = false;
  r.run(14);
  CHECK(r.all(true));
  r.run(1);
  CHECK(r.all(false));
}

static void leftClassFollowsTheWaitThatWasSet() {
  Room r(600);
  AutomationSettings s = defaultSettings();
  s.vacancyMinutes = 30;
  r.rules.setSettings(s);
  r.add("a", 600, 720);
  r.occupied = true;
  r.tick();
  r.occupied = false;
  r.run(29);
  CHECK(r.all(true));
  r.run(1);
  CHECK(r.all(false));
}

static void leftClassStillPreparesTheNext() {
  Room r(600);
  r.add("a", 600, 720);
  r.add("b", 720, 780);
  r.occupied = true;
  r.tick();
  r.occupied = false;
  r.run(100);
  CHECK(r.all(false));
  r.run(6);  // 11:46, the next class is close
  CHECK(r.rules.on(3) && r.lights(false));
}

static void leftBookingStillPreparesTheNext() {
  Room r(600);
  r.book("b", 600, 720);
  r.book("c", 720, 780);
  r.occupied = true;
  r.tick();
  r.occupied = false;
  r.run(106);  // left at 10:00, now 11:46
  CHECK(r.rules.on(3) && r.lights(false));
}

static void arrivalAfterRestartIsStillReported() {
  // It recorded "not arrived", restarted, and they came at 10:40. Without
  // this they would be a No-show.
  Room r(638);
  r.book("b", 600, 720);
  r.tick();
  r.run(2);
  r.occupied = true;
  r.tick();
  CHECK(r.arrivals == 1);
  CHECK(r.absences == 0);
}

static void restartMidBookingRecordsNoNoShow() {
  Room r(640);
  r.book("b", 600, 720);
  r.tick();
  r.run(40);
  CHECK(r.absences == 0);
}

static void takenBookingIsWatchedAfresh() {
  Room r(595);
  r.book("b", 600, 720);
  r.tick();
  r.run(40);  // 10:35, and somebody books the rest from 10:30
  CHECK(r.absences == 1);
  r.list[0].end = 630;
  r.book("c", 630, 720);
  r.tick();
  CHECK(r.rules.on(3) && r.lights(false));
  r.occupied = true;
  r.tick();
  CHECK(r.all(true));
  CHECK(r.absences == 1 && r.arrivals == 0);  // the new person is not late
}

static void oledSaysBooked() {
  Session list[2];
  list[0] = session("b", 600, 720, "FYP testing");
  list[0].booking = true;
  list[1] = session("a", 780, 840, "Networks");
  char line[kOledColumns + 1];
  scheduleLine(list, 2, 610, line);
  CHECK(strcmp(line, "BOOKED till 12:00") == 0);
  scheduleLine(list, 2, 790, line);
  CHECK(strcmp(line, "Networks till 14:00") == 0);
  scheduleLine(list, 2, 590, line);
  CHECK(strcmp(line, "Free till 10:00") == 0);
}

static void t3NoShow() {
  Room r(585);
  r.add("a", 600, 720);
  r.tick();
  r.run(29);
  CHECK(r.rules.on(3) && r.lights(false));
  r.run(1);
  CHECK(r.all(false));
  CHECK(r.rules.reason(0) == Reason::NoShow);
  CHECK(r.absences == 1);
  r.run(20);
  CHECK(r.absences == 1);
  r.occupied = true;
  r.tick();
  CHECK(r.all(true));
  r.occupied = false;
  r.run(14);
  CHECK(r.all(true));
  r.run(1);
  CHECK(r.all(false));  // they left again
  CHECK(r.rules.reason(3) == Reason::Vacancy && r.absences == 1);
}

static void arrivalInTimeIsNotAbsent() {
  Room r(600);
  r.add("a", 600, 720);
  r.tick();
  r.run(10);
  r.occupied = true;
  r.tick();
  r.occupied = false;
  r.run(40);
  CHECK(r.absences == 0);
  CHECK(r.all(false));  // everyone left, which is not an absence
}

static void restartMidClassRecordsNoAbsence() {
  Room r(640);
  r.add("a", 600, 720);
  r.tick();
  CHECK(r.rules.on(3) && r.lights(false));
  r.run(16);
  CHECK(r.all(false));
  CHECK(r.absences == 0);
}

static void sameClassAnotherDayIsWatchedAgain() {
  Room r(600);
  r.add("a", 600, 720);
  r.tick();
  r.run(15);
  CHECK(r.absences == 1);
  r.run(24 * 60);
  CHECK(r.absences == 2);
}

static void nextClassOutranksNoShow() {
  Room r(600);
  r.add("a", 600, 660);
  r.add("b", 660, 720);
  r.tick();
  r.run(44);
  CHECK(r.all(false));
  r.run(1);
  CHECK(r.rules.on(3) && r.lights(false));
  r.occupied = true;
  r.tick();
  CHECK(r.all(true));
}

static void t5ManualUntilEmptyFifteen() {
  Room r(700);
  r.occupied = true;
  r.tick();
  r.rules.setManual(0, false, r.now);
  r.run(300);
  CHECK(!r.rules.on(0));  // no two-hour limit
  r.occupied = false;
  r.run(14);
  CHECK(r.rules.manual(0));
  r.run(1);
  CHECK(!r.rules.manual(0));
}

static void manualInAnEmptyRoomCountsFromThePress() {
  Room r(700);
  r.tick();
  r.run(60);
  r.rules.setManual(0, true, r.now);
  r.run(14);
  CHECK(r.rules.on(0));
  r.run(1);
  CHECK(!r.rules.on(0));
}

static void keptOnStaysOnInAnEmptyRoom() {
  Room r(700);
  r.tick();
  r.run(60);
  CHECK(r.rules.setManual(0, true, r.now, 120 * 60));  // keep on 2 hours
  CHECK(r.rules.holdLeft(0, r.now) == 120 * 60);
  r.run(119);
  CHECK(r.rules.on(0) && r.rules.manual(0));  // nobody seen, still on
  r.run(1);
  // Over: then the usual 15 minutes of an empty room.
  r.run(14);
  CHECK(r.rules.on(0));
  r.run(1);
  CHECK(!r.rules.on(0) && !r.rules.manual(0));
}

static void backToAutomaticEndsAHold() {
  Room r(700);
  r.tick();
  r.rules.setManual(0, true, r.now, 60 * 60);
  r.rules.setAutomatic(0);
  CHECK(r.rules.holdLeft(0, r.now) == 0);
  r.run(16);
  CHECK(!r.rules.on(0));
}

static void manualBeatsTimetable() {
  Room r(605);
  r.add("a", 600, 720);
  r.occupied = true;
  r.tick();
  r.rules.setManual(3, false, r.now);
  r.run(5);
  CHECK(!r.rules.on(3));
  r.rules.allAutomatic();
  r.tick();
  CHECK(r.rules.on(3));
}

static void alarmKeepsLightsAndCutsCooling() {
  Room r(700);
  r.occupied = true;
  r.tick();
  r.alarm = true;
  r.tick();
  CHECK(r.rules.on(0) && r.rules.on(1) && r.rules.on(2));
  CHECK(!r.rules.on(3));
  r.occupied = false;
  r.run(120);
  CHECK(r.rules.on(0) && r.rules.on(1) && r.rules.on(2));
}

static void alarmBlocksCoolingButNotLights() {
  Room r(700);
  r.alarm = true;
  r.tick();
  CHECK(!r.rules.setManual(3, true, r.now));
  CHECK(!r.rules.toggleCooling(r.now));
  CHECK(r.rules.setManual(0, true, r.now));
  r.tick();
  CHECK(r.rules.on(0));
  CHECK(!r.rules.on(3));
}

static void coolingWaitsForRoomCheck() {
  Room r(700);
  r.add("a", 690, 780);
  r.occupied = true;
  r.tick();
  r.alarm = true;
  r.run(30);
  CHECK(!r.rules.on(3));
  r.alarm = false;
  r.tick();
  CHECK(r.rules.on(3));
}

static void spareSlotFollowsItsKind() {
  Room r(700);
  r.occupied = true;
  r.tick();
  CHECK(!r.rules.on(4));
  CHECK(!r.rules.setManual(4, true, r.now));
  r.rules.setKind(4, Kind::Light);
  r.tick();
  CHECK(r.rules.on(4));
  r.alarm = true;
  r.tick();
  CHECK(r.rules.on(4));
}

static void worksWithoutAClock() {
  Room r(-1);
  r.add("a", 0, 1439);
  r.tick();
  CHECK(r.all(false));
  r.occupied = true;
  r.tick();
  // Without a clock there is no class, so no cooling.
  CHECK(r.lights(true) && !r.rules.on(3));
}

static void buttonFourCycle() {
  Room r(700);
  Automation &a = r.rules;
  a.cycleLights(r.now);
  CHECK(a.on(0) && a.on(1) && a.on(2));
  a.cycleLights(r.now);
  CHECK(!a.on(0) && a.on(1) && !a.on(2));
  a.cycleLights(r.now);
  CHECK(a.on(0) && a.on(1) && !a.on(2));
  a.cycleLights(r.now);
  CHECK(!a.on(0) && !a.on(1) && !a.on(2));
}

static void buttonTwoTogglesCooling() {
  Room r(700);
  CHECK(r.rules.toggleCooling(r.now));
  CHECK(r.rules.on(3));
  CHECK(r.rules.toggleCooling(r.now));
  CHECK(!r.rules.on(3));
}

// --- Schedule ---------------------------------------------------------------

static void timesParse() {
  CHECK(minutesOf("10:00 AM") == 600);
  CHECK(minutesOf("12:00 AM") == 0);
  CHECK(minutesOf("12:15 pm") == 735);
  CHECK(minutesOf("2:30 PM") == 870);
  CHECK(minutesOf("14:00") == 840);
  CHECK(minutesOf("24:00") == -1);
  CHECK(minutesOf("13:00 PM") == -1);
  CHECK(minutesOf("9:70") == -1);
  CHECK(minutesOf("soon") == -1);
  CHECK(minutesOf("") == -1);
  CHECK(minutesOf(nullptr) == -1);
}

static void oledLineFits() {
  char line[kOledColumns + 1];
  Session list[1] = {session("a", 840, 960, "Advanced Computer Networks")};
  scheduleLine(list, 1, 700, line);
  CHECK(strcmp(line, "Free till 14:00") == 0);
  scheduleLine(list, 1, 850, line);
  CHECK(strlen(line) <= 21);
  CHECK(strstr(line, "till 16:00") != nullptr);
  scheduleLine(list, 1, 1000, line);
  CHECK(strcmp(line, "Free today") == 0);
  Session other[1] = {session("b", 600, 700, "\xE5\xAE\x9E\xE9\xAA\x8C")};
  scheduleLine(other, 1, 650, line);
  CHECK(strcmp(line, "Class till 11:40") == 0);
}

// --- Random sequences: the promises that must never break -------------------

static void randomSequencesKeepTheSafetyPromises() {
  uint32_t seed = 12345;
  auto random = [&seed]() {
    seed = seed * 1664525u + 1013904223u;
    return seed >> 8;
  };
  for (int run = 0; run < 300; run++) {
    Air air;
    Room room(600);
    air.warm();
    int mv = 550;
    float temp = 25;
    for (int step = 0; step < 1500; step++) {
      if (random() % 40 == 0) {
        const int levels[] = {20, 550, 550, 550, 900, 1100, 1300, 1700, 2500, 6000};
        mv = levels[random() % 10];
      }
      if (random() % 60 == 0) {
        const float levels[] = {25, 25, 25, 39, 42, 46, NAN};
        temp = levels[random() % 7];
      }
      const bool alarmBefore = air.safety.alarmActive();
      const bool highBefore = air.safety.high();
      air.feed(1, mv, temp);
      // Nothing the sensors do can end a High alarm; a Medium one ends only
      // with a working sensor and normal air.
      if (highBefore) CHECK(air.safety.high());
      if (alarmBefore && !air.safety.alarmActive()) CHECK(mv == 550);

      room.alarm = air.safety.high();
      room.occupied = random() % 3 == 0;
      room.now++;
      room.tick();
      if (random() % 25 == 0) room.rules.setManual(static_cast<int>(random() % 5), true, room.now);
      if (random() % 90 == 0) room.rules.toggleCooling(room.now);
      // Cooling is never on during an alarm.
      if (room.alarm) CHECK(!room.rules.on(3));

      if (random() % 150 == 0 && air.safety.checkRoom()) {
        CHECK(!air.safety.alarmActive());
      }
    }
  }
}

// Demo mode: the lights of an empty room go off after 5 seconds, not 20.
static void demoLightsOffAfterFiveSeconds() {
  Automation rules;
  AutomationInput in = AutomationInput();
  in.nowSeconds = 100;
  in.day = 20414;
  in.minute = 700;
  in.waitSeconds = 20;
  in.vacancySeconds = 5;
  in.occupied = true;
  rules.tick(in);
  CHECK(rules.on(0));
  in.occupied = false;
  for (int i = 0; i < 4; i++) {
    in.nowSeconds++;
    rules.tick(in);
  }
  CHECK(rules.on(0));  // 4 seconds: still on
  in.nowSeconds++;
  rules.tick(in);
  CHECK(!rules.on(0));  // 5 seconds: off
}

// --- DHT11 with a time limit ---------------------------------------------------

// A pretend data line: high or low for so many microseconds, one after
// another; the clock moves one microsecond each time it is read.
struct FakeLine {
  struct Piece {
    bool high;
    uint32_t us;
  };
  Piece pieces[200];
  int count = 0;
  uint32_t now = 0;
  bool flicker = false;  // a loose wire: high and low every 7 us, for ever
  void add(bool high, uint32_t us) { pieces[count++] = {high, us}; }
  bool level() const {
    if (flicker) return (now / 7) % 2 == 0;
    uint32_t t = 0;
    for (int i = 0; i < count; i++) {
      t += pieces[i].us;
      if (now < t) return pieces[i].high;
    }
    return true;  // released: the pull-up
  }
  void frame(const uint8_t d[5]) {
    add(true, 30);  // the released line, before the sensor answers
    add(false, 80);
    add(true, 80);
    for (int bit = 0; bit < 40; bit++) {
      add(false, 50);
      add(true, (d[bit / 8] >> (7 - bit % 8)) & 1 ? 70 : 27);
    }
    add(false, 50);
  }
};

static bool readLine(FakeLine &line, uint8_t out[5]) {
  return dhtReadBits([&] { return line.level(); }, [&] { return line.now++; }, out);
}

static void dhtReadsAFrame() {
  const uint8_t sent[5] = {55, 0, 28, 3, 86};
  FakeLine line;
  line.frame(sent);
  uint8_t got[5];
  CHECK(readLine(line, got));
  for (int i = 0; i < 5; i++) CHECK(got[i] == sent[i]);
  float t = 0, h = 0;
  CHECK(dhtDecode11(got, t, h));
  CHECK(fabs(t - 28.3f) < 0.01f && fabs(h - 55) < 0.01f);
}

// The pin is often switched late, so the answer is read from part-way
// through the sensor's first low: still a good reading.
static void dhtReadsAFrameJoinedLate() {
  const uint8_t sent[5] = {60, 0, 27, 1, 88};
  FakeLine line;
  line.frame(sent);
  line.now = 30 + 70;  // 70 us of the 80 us low already gone
  uint8_t got[5];
  CHECK(readLine(line, got));
  for (int i = 0; i < 5; i++) CHECK(got[i] == sent[i]);
}

static void dhtGivesUpFastOnABadWire() {
  uint8_t got[5];
  FakeLine missing;  // unplugged: the pull-up keeps it high
  CHECK(!readLine(missing, got));
  CHECK(missing.now < 300);
  FakeLine shorted;
  shorted.add(false, 1000000);
  CHECK(!readLine(shorted, got));
  CHECK(shorted.now < 300);
  // Loose: the line flickers and looks like data. Never more than the
  // budget, so the board's watchdog is never reached.
  FakeLine loose;
  loose.flicker = true;
  CHECK(!readLine(loose, got));
  CHECK(loose.now <= 6000 + 400);
}

static void dhtRefusesAWrongChecksumOrNonsense() {
  float t = -99, h = -99;
  const uint8_t wrong[5] = {55, 0, 28, 3, 87};
  CHECK(!dhtDecode11(wrong, t, h));
  const uint8_t silly[5] = {200, 0, 28, 0, 228};
  CHECK(!dhtDecode11(silly, t, h));
  CHECK(t == -99 && h == -99);
}

// Demo mode: a class nobody comes to has its cooling off after 5 seconds.
static void demoCoolingOffAfterFiveSecondsWithNobody() {
  Automation rules;
  Session list[1] = {session("c1", 600, 720)};
  AutomationInput in = AutomationInput();
  in.nowSeconds = 100;
  in.day = 20414;
  in.minute = 600;
  in.waitSeconds = 5;
  in.vacancySeconds = 5;
  in.sessions = list;
  in.sessionCount = 1;
  rules.tick(in);
  CHECK(rules.on(3));  // the class has begun: cooling on
  for (int i = 0; i < 4; i++) {
    in.nowSeconds++;
    rules.tick(in);
  }
  CHECK(rules.on(3));  // 4 seconds: still on
  in.nowSeconds++;
  rules.tick(in);
  CHECK(!rules.on(3));  // 5 seconds, nobody came: off
}

int main() {
  RUN(strongGasSkipsLow);
  RUN(strongGasIsHighAfterThirtySeconds);
  RUN(aDipStartsTheThirtySecondsAgain);
  RUN(demoHighAfterFiveSeconds);
  RUN(eachLevelStartsAboveItsNumber);
  RUN(lowStaysLow);
  RUN(lowThenMediumThenHigh);
  RUN(unattendedMediumBecomesHigh);
  RUN(closedHighGasMayDipAndReturn);
  RUN(closedMediumThatReachesHighIsNew);
  RUN(closedHeatStillSeesHighGas);
  RUN(warmupIgnoresSmoke);
  RUN(coldSensorRaisesNothing);
  RUN(jumpingSensorRaisesNothingAtFirst);
  RUN(gasDuringWarmupIsTold);
  RUN(warmupEndsAtLast);
  RUN(warmupStillSeesHeat);
  RUN(shortPuffIsNothing);
  RUN(t6SuspectedAfterFiveSeconds);
  RUN(suspicionDismissesItself);
  RUN(deadSensorDoesNotDismiss);
  RUN(deadSensorDoesNotClearAnAlarm);
  RUN(saturatedSensorIsAlarmAndFault);
  RUN(faultEnds);
  RUN(heatNeedsTenSeconds);
  RUN(oneFailedTemperatureReadDoesNotRestart);
  RUN(heatClearsBelowForty);
  RUN(adminLevelsAreFollowed);
  RUN(levelsCannotSwitchAlarmsOff);
  RUN(heatAlarmDoesNotNeedTheSmokeSensor);
  RUN(secondCauseMustClearToo);
  RUN(clearingTakesSixtySeconds);
  RUN(technicianClosesWhileStillHigh);
  RUN(technicianClosesOnceTheAirIsBack);
  RUN(nothingToCloseWithoutAnAlarm);
  RUN(mediumClosesByItself);
  RUN(mediumWaitsForAFullMinuteOfNormalAir);
  RUN(deadSensorDoesNotCloseMedium);
  RUN(raisedToHighNeedsATechnician);
  RUN(mediumClosesAfterARestart);
  RUN(mediumClearedByTheOldProgramCloses);
  RUN(heatMakesMediumHigh);
  RUN(technicianRaisesToHigh);
  RUN(highSurvivesPowerCut);
  RUN(neverNormalWithoutAPerson);
  RUN(relapse);
  RUN(t7bAlarmSurvivesPowerCut);
  RUN(restartDuringClearStaysOpen);
  RUN(badSnapshotIsIgnored);
  RUN(t13NewEventAfterTheLast);
  RUN(closedGasStaysQuietWhileHigh);
  RUN(closedGasWaitsForNormalAir);
  RUN(closedGasStillSeesHeat);
  RUN(closedHeatNeedsToGetHotter);
  RUN(brokenSensorIsNotWorse);
  RUN(watchEndsOnceTheAirIsNormal);
  RUN(watchSurvivesPowerCut);
  RUN(millisWrapDoesNotBreakTimers);
  RUN(medianIgnoresSpikes);
  RUN(highReadingFollowsTheLowLevel);
  RUN(t1EmptyFifteenMinutesTurnsOff);
  RUN(demoLightsOffAfterFiveSeconds);
  RUN(demoCoolingOffAfterFiveSecondsWithNobody);
  RUN(dhtReadsAFrame);
  RUN(dhtReadsAFrameJoinedLate);
  RUN(dhtGivesUpFastOnABadWire);
  RUN(dhtRefusesAWrongChecksumOrNonsense);
  RUN(t2PreparedFifteenMinutesBefore);
  RUN(t3NoShow);
  RUN(arrivalInTimeIsNotAbsent);
  RUN(restartMidClassRecordsNoAbsence);
  RUN(sameClassAnotherDayIsWatchedAgain);
  RUN(nextClassOutranksNoShow);
  RUN(t5ManualUntilEmptyFifteen);
  RUN(manualInAnEmptyRoomCountsFromThePress);
  RUN(keptOnStaysOnInAnEmptyRoom);
  RUN(backToAutomaticEndsAHold);
  RUN(manualBeatsTimetable);
  RUN(bookingArrivalInFifteenMinutesIsNormal);
  RUN(lateBookingIsNotANoShow);
  RUN(bookingNobodyCame);
  RUN(leftBookingLetsGoAfterFifteenMinutes);
  RUN(leftClassGoesOffUntilSomeoneReturns);
  RUN(aShortReturnToClassStartsTheWaitAgain);
  RUN(leftClassFollowsTheWaitThatWasSet);
  RUN(leftClassStillPreparesTheNext);
  RUN(leftBookingStillPreparesTheNext);
  RUN(arrivalAfterRestartIsStillReported);
  RUN(restartMidBookingRecordsNoNoShow);
  RUN(takenBookingIsWatchedAfresh);
  RUN(oledSaysBooked);
  RUN(lightsComeOnWhenSomeoneWalksInEarly);
  RUN(lightsComeOnWhenTheClassArrives);
  RUN(steppingOutBeforeClassKeepsTheUsualWait);
  RUN(backToBackClassDoesNotGoDark);
  RUN(lightsByHandInAnEmptyRoomBeforeClass);
  RUN(anOffLightIsNotWaitingToSwitchOff);
  RUN(alarmKeepsLightsAndCutsCooling);
  RUN(alarmBlocksCoolingButNotLights);
  RUN(coolingWaitsForRoomCheck);
  RUN(coolingFollowsClassesNotPeople);
  RUN(coolingGoesWhenABookingIsLeft);
  RUN(spareSlotFollowsItsKind);
  RUN(worksWithoutAClock);
  RUN(buttonFourCycle);
  RUN(buttonTwoTogglesCooling);
  RUN(timesParse);
  RUN(oledLineFits);
  RUN(randomSequencesKeepTheSafetyPromises);
  printf("%d tests, %d checks, %d failures\n", tests, checks, failures);
  return failures == 0 ? 0 : 1;
}
