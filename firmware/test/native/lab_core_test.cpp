// Tests for the board's decisions, run on a computer: see run_tests.bat.
#include <math.h>
#include <stdio.h>

#include "../../lib/lab_core/src/lab_automation.h"
#include "../../lib/lab_core/src/lab_closing.h"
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
  void alarm() { warm(); feed(5, 2500); }
};

// --- Safety -----------------------------------------------------------------

static void warmupIgnoresSmoke() {
  Air a;
  CHECK(a.feed(170, 2600) == 0);
  CHECK(a.safety.warmingUp());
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
  CHECK(a.feed(5, 1500) == 0);
  CHECK(a.feed(1, 1500) == kEventSuspected);
  CHECK(!a.safety.alarmActive());
}

static void t6bStrongGasConfirmsDirectly() {
  Air a;
  a.warm();
  CHECK(a.feed(3, 2500) == 0);
  const uint16_t e = a.feed(1, 2500);
  CHECK(e & kEventConfirmed);
  CHECK(!(e & kEventSuspected));
}

static void t7ConfirmedAfterThirtyMore() {
  Air a;
  a.warm();
  a.feed(6, 1500);
  CHECK(a.feed(29, 1500) == 0);
  CHECK(a.feed(1, 1500) == kEventConfirmed);
}

static void suspicionDismissesItself() {
  Air a;
  a.warm();
  a.feed(6, 1500);
  CHECK(a.feed(30, 700) == 0);
  CHECK(a.feed(1, 700) == kEventDismissed);
  CHECK(a.safety.state() == SafetyState::Normal);
}

static void betweenLevelsHoldsSuspicion() {
  Air a;
  a.warm();
  a.feed(6, 1500);
  CHECK(a.feed(120, 1100) == 0);
  CHECK(a.safety.state() == SafetyState::Suspected);
}

static void deadSensorDoesNotDismiss() {
  Air a;
  a.warm();
  a.feed(6, 1500);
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
  const uint16_t e = a.feed(12, 6000);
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
  CHECK(a.feed(11, 550, 45) == kEventConfirmed);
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
  a.safety.setLevels({1500, 40});
  a.warm();
  CHECK(a.feed(10, 1400) == 0);  // below the new smoke level
  CHECK(a.feed(6, 1600) == kEventSuspected);
  Air h;
  h.safety.setLevels({1500, 40});
  h.warm();
  CHECK(h.feed(11, 550, 41) == kEventConfirmed);
  CHECK(!(h.feed(61, 550, 36) & kEventCleared));  // must cool below 35
  CHECK(h.feed(61, 550, 34) & kEventCleared);
}

static void levelsCannotSwitchAlarmsOff() {
  const AlarmLevels high = clampLevels({30000, 99});
  CHECK(high.smokeMv == kSmokeLevelMaxMv && high.heatC == kHeatLevelMaxC);
  const AlarmLevels low = clampLevels({0, 0});
  CHECK(low.smokeMv == kSmokeLevelMinMv && low.heatC == kHeatLevelMinC);
  Air a;
  a.safety.setLevels({30000, 99});
  a.warm();
  CHECK(a.feed(6, 2100) & kEventSuspected);  // 2000 mV is the highest level
  CHECK(a.feed(11, 550, 51) & kEventConfirmed);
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
  a.alarm();
  CHECK(a.feed(60, 700) == 0);
  CHECK(a.feed(1, 700) == kEventCleared);
  CHECK(a.safety.alarmActive());
}

static void t8CannotCheckWhileHigh() {
  Air a;
  a.alarm();
  CHECK(a.safety.checkRoom() == kEventNone);
  a.feed(61, 700);
  CHECK(a.safety.canCheckRoom());
  a.feed(1, 1100);
  CHECK(!a.safety.canCheckRoom());
  CHECK(a.safety.checkRoom() == kEventNone);
  a.feed(1, 700);
  CHECK(a.safety.checkRoom() == kEventChecked);
  CHECK(a.safety.state() == SafetyState::Normal);
}

static void neverNormalWithoutAPerson() {
  Air a;
  a.alarm();
  a.feed(24 * 3600, 550);
  CHECK(a.safety.state() == SafetyState::Clear);
}

static void relapse() {
  Air a;
  a.alarm();
  a.feed(61, 700);
  CHECK(a.feed(6, 1500) & kEventRelapsed);
  CHECK(a.safety.state() == SafetyState::Confirmed);
}

static void t7bAlarmSurvivesPowerCut() {
  Air a;
  a.alarm();
  Air b;
  b.safety.restore(a.safety.snapshot());
  CHECK(b.safety.state() == SafetyState::Confirmed);
  CHECK(!(b.feed(170, 550) & kEventCleared));
  CHECK(b.feed(75, 550) & kEventCleared);
}

static void restartDuringClearStillWaits() {
  Air a;
  a.alarm();
  a.feed(61, 700);
  Air b;
  b.safety.restore(a.safety.snapshot());
  b.feed(10, 550);
  CHECK(!b.safety.canCheckRoom());
  CHECK(b.safety.alarmActive());
}

static void badSnapshotIsIgnored() {
  Safety s;
  SafetySnapshot saved = {9, 1};
  s.restore(saved);
  CHECK(s.state() == SafetyState::Normal);
}

static void t13NewEventAfterTheLast() {
  Air a;
  a.alarm();
  a.feed(61, 700);
  a.safety.checkRoom();
  CHECK(a.feed(5, 2500) & kEventConfirmed);
}

static void millisWrapDoesNotBreakTimers() {
  Air a(0xFFFFFFFFu - 182000u);
  a.warm();
  CHECK(a.feed(4, 2500) & kEventConfirmed);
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
  bool occupied, suspected, alarm;
  int absences, arrivals;

  explicit Room(int startMinute)
      : count(0), now(100), second(startMinute < 0 ? -1 : startMinute * 60), day(20414),
        occupied(false), suspected(false), alarm(false), absences(0), arrivals(0) {}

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
    in.suspected = suspected;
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

static void leftClassStaysOn() {
  Room r(600);
  r.add("a", 600, 720);
  r.occupied = true;
  r.tick();
  r.occupied = false;
  r.run(100);
  CHECK(r.all(true));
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
  r.run(30);
  CHECK(r.all(true));  // attended, so the class keeps the room on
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
  CHECK(r.all(true));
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

static void suspicionCutsNothing() {
  Room r(700);
  r.occupied = true;
  r.tick();
  r.suspected = true;
  r.occupied = false;
  r.run(30);
  CHECK(r.lights(true));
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
      air.feed(1, mv, temp);
      // Nothing the sensors do can end an alarm.
      if (alarmBefore) CHECK(air.safety.alarmActive());

      room.alarm = air.safety.alarmActive();
      room.suspected = air.safety.state() == SafetyState::Suspected;
      room.occupied = random() % 3 == 0;
      room.now++;
      room.tick();
      if (random() % 25 == 0) room.rules.setManual(static_cast<int>(random() % 5), true, room.now);
      if (random() % 90 == 0) room.rules.toggleCooling(room.now);
      // Cooling is never on during an alarm.
      if (room.alarm) CHECK(!room.rules.on(3));

      if (random() % 150 == 0 && air.safety.checkRoom()) {
        CHECK(mv <= kSmokeSuspectMv);
        CHECK(!air.safety.alarmActive());
      }
    }
  }
}

// A5: once, after the last session, once the room has stayed empty.
static void closingCheckWaitsForTheLastSessionAndAnEmptyRoom() {
  Session s[2] = {};
  s[0].start = 9 * 60;
  s[0].end = 11 * 60;
  s[1].start = 14 * 60;
  s[1].end = 16 * 60;
  ClosingCheck c;
  ClosingCheck::Input in = {};
  in.day = 100;
  in.minute = 12 * 60;  // between the two: not yet
  in.nowSeconds = 1000;
  in.sessions = s;
  in.sessionCount = 2;
  in.emptyWaitSeconds = 60;
  for (int i = 0; i < 120; i++, in.nowSeconds++) CHECK(!c.tick(in));
  in.minute = 16 * 60;  // after the last
  in.occupied = true;
  for (int i = 0; i < 120; i++, in.nowSeconds++) CHECK(!c.tick(in));
  in.occupied = false;
  int fired = 0;
  for (int i = 0; i < 59; i++, in.nowSeconds++) fired += c.tick(in);
  CHECK(fired == 0);
  for (int i = 0; i < 600; i++, in.nowSeconds++) fired += c.tick(in);
  CHECK(fired == 1);  // once a day
  in.day = 101;
  for (int i = 0; i < 120; i++, in.nowSeconds++) fired += c.tick(in);
  CHECK(fired == 2);  // and again the next day
}

static void closingCheckHoldsTheLightsBriefly() {
  Session s = {};
  s.start = 9 * 60;
  s.end = 10 * 60;
  ClosingCheck c;
  ClosingCheck::Input in = {};
  in.day = 5;
  in.minute = 11 * 60;
  in.nowSeconds = 50;
  in.sessions = &s;
  in.sessionCount = 1;
  in.emptyWaitSeconds = 10;
  bool fired = false;
  for (int i = 0; i < 20 && !fired; i++) fired = c.tick(in), in.nowSeconds++;
  CHECK(fired);
  CHECK(c.holdingLights(in.nowSeconds));
  CHECK(!c.holdingLights(in.nowSeconds + kClosingHoldSeconds));  // never longer
  c.photoTaken();
  CHECK(!c.holdingLights(in.nowSeconds));
}

static void closingCheckSkipsAlarmsDaysWithoutClassesAndNoClock() {
  Session s = {};
  s.start = 9 * 60;
  s.end = 10 * 60;
  ClosingCheck c;
  ClosingCheck::Input in = {};
  in.day = 5;
  in.minute = 11 * 60;
  in.nowSeconds = 50;
  in.sessions = &s;
  in.sessionCount = 1;
  in.emptyWaitSeconds = 10;
  in.alarm = true;
  int fired = 0;
  for (int i = 0; i < 100; i++, in.nowSeconds++) fired += c.tick(in);
  in.alarm = false;
  in.sessionCount = 0;
  for (int i = 0; i < 100; i++, in.nowSeconds++) fired += c.tick(in);
  in.sessionCount = 1;
  in.minute = -1;
  for (int i = 0; i < 100; i++, in.nowSeconds++) fired += c.tick(in);
  CHECK(fired == 0);
  // A demo may show it again the same day.
  in.minute = 11 * 60;
  for (int i = 0; i < 100; i++, in.nowSeconds++) fired += c.tick(in);
  CHECK(fired == 1);
  c.allowAgain();
  for (int i = 0; i < 100; i++, in.nowSeconds++) fired += c.tick(in);
  CHECK(fired == 2);
}

int main() {
  RUN(warmupIgnoresSmoke);
  RUN(warmupStillSeesHeat);
  RUN(shortPuffIsNothing);
  RUN(t6SuspectedAfterFiveSeconds);
  RUN(t6bStrongGasConfirmsDirectly);
  RUN(t7ConfirmedAfterThirtyMore);
  RUN(suspicionDismissesItself);
  RUN(betweenLevelsHoldsSuspicion);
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
  RUN(t8CannotCheckWhileHigh);
  RUN(neverNormalWithoutAPerson);
  RUN(relapse);
  RUN(t7bAlarmSurvivesPowerCut);
  RUN(restartDuringClearStillWaits);
  RUN(badSnapshotIsIgnored);
  RUN(t13NewEventAfterTheLast);
  RUN(millisWrapDoesNotBreakTimers);
  RUN(medianIgnoresSpikes);
  RUN(t1EmptyFifteenMinutesTurnsOff);
  RUN(t2PreparedFifteenMinutesBefore);
  RUN(t3NoShow);
  RUN(arrivalInTimeIsNotAbsent);
  RUN(restartMidClassRecordsNoAbsence);
  RUN(sameClassAnotherDayIsWatchedAgain);
  RUN(nextClassOutranksNoShow);
  RUN(t5ManualUntilEmptyFifteen);
  RUN(manualInAnEmptyRoomCountsFromThePress);
  RUN(manualBeatsTimetable);
  RUN(bookingArrivalInFifteenMinutesIsNormal);
  RUN(lateBookingIsNotANoShow);
  RUN(bookingNobodyCame);
  RUN(leftBookingLetsGoAfterFifteenMinutes);
  RUN(leftClassStaysOn);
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
  RUN(suspicionCutsNothing);
  RUN(spareSlotFollowsItsKind);
  RUN(worksWithoutAClock);
  RUN(buttonFourCycle);
  RUN(buttonTwoTogglesCooling);
  RUN(timesParse);
  RUN(oledLineFits);
  RUN(randomSequencesKeepTheSafetyPromises);
  RUN(closingCheckWaitsForTheLastSessionAndAnEmptyRoom);
  RUN(closingCheckHoldsTheLightsBriefly);
  RUN(closingCheckSkipsAlarmsDaysWithoutClassesAndNoClock);
  printf("%d tests, %d checks, %d failures\n", tests, checks, failures);
  return failures == 0 ? 0 : 1;
}
