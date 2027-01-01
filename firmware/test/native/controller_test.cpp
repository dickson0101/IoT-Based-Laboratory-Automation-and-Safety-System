// The board's whole controller, with fake sensors, flash and clock.
#include <stdlib.h>

#include "fake_board.h"

#include "../../src/controller.cpp"

namespace fake {
uint64_t ms = 0;
uint64_t bootMs = 0;
time_t wallBase = 0;
int pins[50];
int mq2Mv = 600;
float tempC = 25;
uint64_t stopAt = 0;
std::map<std::string, std::vector<uint8_t>> flash;
bool flashBroken = false;
}  // namespace fake
FakeSerial Serial;

static int pressed[4];
void panelButton(int index) { pressed[index]++; }

static int checks = 0, failures = 0, tests = 0;
static const char *current = "";
#define CHECK(condition)                                                   \
  do {                                                                     \
    checks++;                                                              \
    if (!(condition)) {                                                    \
      failures++;                                                          \
      printf("FAIL %s line %d: %s\n", current, __LINE__, #condition);      \
    }                                                                      \
  } while (0)
#define RUN(test)    \
  do {               \
    current = #test; \
    tests++;         \
    fresh();         \
    test();          \
  } while (0)

// A restart: RAM is lost, flash stays, output pins drop.
static void boot() {
  fake::bootMs = fake::ms;
  safety = lab::Safety();
  automation = lab::Automation();
  monitor = lab::Monitor();
  problems = 0;
  recoveries = 0;
  demoOn = false;
  demoFrom = 0;
  demoStart = -1;
  smokeMedian = lab::Median5();
  memset(&saved, 0, sizeof(saved));
  memset(&savedOnFlash, 0, sizeof(savedOnFlash));
  memset(events, 0, sizeof(events));
  memset(today, 0, sizeof(today));
  memset(down, 0, sizeof(down));
  weekCount = todayCount = 0;
  todayDay = -1;
  todayStale = tickWanted = true;
  eventsChanged = setupChanged = weekChanged = bookedChanged = false;
  photoWanted = motionSinceTick = false;
  cancelledDay = -1;
  cancelledCount = 0;
  outputsBegin();
  controllerBegin();
}

static void run(int seconds) {
  fake::stopAt = fake::ms + seconds * 1000ULL;
  try {
    controlTask(nullptr);
  } catch (const fake::Stop &) {
  }
}

static const time_t kMondayNine = 1795395600;  // Monday 23 Nov 2026, 09:00 in UTC+8

static void fresh() {
  fake::ms = 0;
  fake::wallBase = kMondayNine;
  fake::flash.clear();
  fake::flashBroken = false;
  memset(fake::pins, 0, sizeof(fake::pins));
  memset(pressed, 0, sizeof(pressed));
  fake::mq2Mv = 600;
  fake::tempC = 25;
  boot();
}

static bool relay() { return fake::pins[OUTPUT_PINS[3]] == HIGH; }
static bool mainLight() { return fake::pins[OUTPUT_PINS[0]] == HIGH; }
static void someoneIn(bool yes) { fake::pins[PIN_RADAR] = yes ? HIGH : LOW; }

static void startAlarm() {
  someoneIn(true);
  run(185);
  fake::mq2Mv = 2600;
  run(40);  // Medium after 5 s, High after 30 s
}

static int pending() {
  int count = 0;
  for (const LabEvent &e : events) count += e.id[0] != '\0' && e.dirty;
  return count;
}

static void startsWithEverythingOff() {
  for (int pin : OUTPUT_PINS) CHECK(fake::pins[pin] == LOW);
  CHECK(pending() == 0);
}

static void occupancySwitchesOn() {
  someoneIn(true);
  run(3);
  // No class or booking: the lights, not the cooling (2026-11-27).
  CHECK(mainLight() && !relay());
}

static void smokeCutsCoolingAndKeepsLights() {
  startAlarm();
  const Status s = controllerSnapshot();
  CHECK(s.safety == lab::SafetyState::Confirmed && s.level == lab::GasLevel::High);
  CHECK(mainLight() && !relay());
  CHECK(controllerTakePhotoRequest());
  CHECK(!requestSlot(3, true, true));
  LabEvent e;
  CHECK(controllerNextEvent(&e));
  CHECK(strcmp(e.id, s.eventId) == 0);
  CHECK(e.stage == Stage::Confirmed && e.category == Category::Safety && e.occurredAt != 0);
}

static void alarmSurvivesPowerCut() {
  startAlarm();
  const Status before = controllerSnapshot();
  fake::mq2Mv = 600;
  boot();
  CHECK(mainLight() && !relay());  // before any reading
  run(120);                        // still warming: not evidence of clean air
  const Status after = controllerSnapshot();
  CHECK(after.safety == lab::SafetyState::Confirmed);
  CHECK(strcmp(after.eventId, before.eventId) == 0);
  CHECK(!relay());
  CHECK(pending() == 1);
}

static void startMedium() {
  someoneIn(true);
  run(185);
  fake::mq2Mv = 1000;
  run(40);
}

static void technicianClosesWhenTheAirIsBack() {
  startAlarm();
  const Status s = controllerSnapshot();
  fake::mq2Mv = 600;
  run(70);
  CHECK(controllerSnapshot().canCheck);
  CHECK(!relay());
  CHECK(!requestRoomCheck("evt-other", Outcome::Test, "Aina", CheckedHow::Person));
  CHECK(!requestRoomCheck(s.eventId, Outcome::None, "Aina", CheckedHow::Person));
  CHECK(requestRoomCheck(s.eventId, Outcome::Test, "Aina", CheckedHow::Person));
  run(2);
  CHECK(controllerSnapshot().safety == lab::SafetyState::Normal);
  CHECK(controllerSnapshot().eventId[0] == '\0');
  CHECK(mainLight() && !relay());  // no class, so no cooling to give back
  LabEvent e;
  CHECK(controllerNextEvent(&e));
  CHECK(e.stage == Stage::Checked && e.outcome == Outcome::Test && e.closedAt != 0);
  CHECK(e.how == CheckedHow::Person);
}

// 2026-12-19: no waiting for the gas to fall.
static void technicianClosesWhileStillHigh() {
  startAlarm();  // 2600 mV
  char first[32];
  lab::copyText(first, controllerSnapshot().eventId, sizeof(first));
  CHECK(controllerSnapshot().canCheck);
  CHECK(requestRoomCheck(first, Outcome::False, "Aina", CheckedHow::Camera));
  run(2);
  const Status s = controllerSnapshot();
  CHECK(s.safety == lab::SafetyState::Paused);
  CHECK(s.level == lab::GasLevel::None);
  CHECK(s.eventId[0] == '\0');
  CHECK(strcmp(s.pausedBy, "Aina") == 0);
  const LabEvent *e = findEvent(first);
  CHECK(e != nullptr && e->stage == Stage::Checked && e->outcome == Outcome::False);
  CHECK(e->how == CheckedHow::Camera && strcmp(e->checkedBy, "Aina") == 0);
  // The cooling may be used again.
  CHECK(requestSlot(3, true, true));
  run(2);
  CHECK(relay());
  // Still high, even higher, an hour later: the same gas stays quiet.
  fake::mq2Mv = 3000;
  run(3600);
  CHECK(controllerSnapshot().safety == lab::SafetyState::Paused);
  // Normal air first, then gas again: a new alarm with a new record.
  fake::mq2Mv = 600;
  run(70);
  CHECK(controllerSnapshot().safety == lab::SafetyState::Normal);
  fake::mq2Mv = 2600;
  run(40);
  CHECK(controllerSnapshot().safety == lab::SafetyState::Confirmed);
  CHECK(strcmp(controllerSnapshot().eventId, first) != 0);
  CHECK(controllerSnapshot().pausedBy[0] == '\0');
}

static void nextAlarmIsANewEvent() {
  startAlarm();
  char first[32];
  lab::copyText(first, controllerSnapshot().eventId, sizeof(first));
  fake::mq2Mv = 600;
  run(70);
  CHECK(requestRoomCheck(first, Outcome::False, "Aina", CheckedHow::Person));
  run(3);
  fake::mq2Mv = 2600;
  run(10);
  CHECK(controllerSnapshot().eventId[0] != '\0');
  CHECK(strcmp(controllerSnapshot().eventId, first) != 0);
  CHECK(pending() == 2);
}

// Medium: shown and told to technicians in the app, the cooling stays as it was.
static void mediumKeepsTheCooling() {
  CHECK(requestSlot(3, true, true));
  startMedium();
  const Status s = controllerSnapshot();
  CHECK(s.safety == lab::SafetyState::Confirmed);
  CHECK(s.level == lab::GasLevel::Medium);
  CHECK(s.canRaise);
  CHECK(relay());
  const LabEvent *e = findEvent(s.eventId);
  CHECK(e != nullptr && !e->high);
}

static void mediumBecomesHighAfterTenMinutes() {
  startMedium();
  run(9 * 60);
  CHECK(controllerSnapshot().level == lab::GasLevel::Medium);
  controllerTakePhotoRequest();
  run(70);
  const Status s = controllerSnapshot();
  CHECK(s.level == lab::GasLevel::High);
  CHECK(!s.canRaise);
  CHECK(!relay());
  CHECK(controllerTakePhotoRequest());
  const LabEvent *e = findEvent(s.eventId);
  CHECK(e != nullptr && e->high && e->raisedBy[0] == '\0');
}

// Fire, or a real problem, seen by a technician: High at once.
static void technicianRaisesToHigh() {
  CHECK(requestSlot(3, true, true));
  startMedium();
  const Status s = controllerSnapshot();
  CHECK(!requestRaiseHigh("evt-other", "Aina", CheckedHow::Camera));
  controllerTakePhotoRequest();
  CHECK(requestRaiseHigh(s.eventId, "Aina", CheckedHow::Camera));
  CHECK(!requestRaiseHigh(s.eventId, "Aina", CheckedHow::Camera));  // once
  run(2);
  CHECK(controllerSnapshot().level == lab::GasLevel::High);
  CHECK(!relay());
  CHECK(controllerTakePhotoRequest());
  const LabEvent *e = findEvent(s.eventId);
  CHECK(e != nullptr && e->high && strcmp(e->raisedBy, "Aina") == 0);
  CHECK(e->how == CheckedHow::Camera);
  // Closed later as a real problem.
  CHECK(requestRoomCheck(s.eventId, Outcome::Real, "Aina", CheckedHow::Person));
  CHECK(e->stage == Stage::Checked && e->outcome == Outcome::Real);
}

static void closedAlarmSurvivesRestart() {
  startAlarm();
  CHECK(requestRoomCheck(controllerSnapshot().eventId, Outcome::False, "Aina", CheckedHow::Person));
  run(2);
  boot();
  run(5);
  CHECK(controllerSnapshot().safety == lab::SafetyState::Paused);
  CHECK(strcmp(controllerSnapshot().pausedBy, "Aina") == 0);
}

static void changeDuringUploadIsNotLost() {
  startAlarm();
  LabEvent sent;
  CHECK(controllerNextEvent(&sent));
  fake::mq2Mv = 600;
  run(70);  // becomes Clear while the first version is on its way
  controllerEventSaved(sent);
  LabEvent again;
  CHECK(controllerNextEvent(&again));
  CHECK(again.stage == Stage::Clear && again.created);
  controllerEventSaved(again);
  CHECK(!controllerNextEvent(&again));
}

static void offlineEventWaitsForTheClock() {
  fake::wallBase = 0;
  boot();
  startAlarm();
  LabEvent e;
  CHECK(!controllerNextEvent(&e));
  CHECK(!relay());  // safety did not need the clock
  fake::mq2Mv = 600;
  run(100);
  fake::wallBase = kMondayNine;
  run(2);
  CHECK(controllerNextEvent(&e));
  const time_t expected = kMondayNine + 189;
  CHECK(e.occurredAt + 6 > static_cast<uint32_t>(expected));
  CHECK(e.occurredAt < static_cast<uint32_t>(expected) + 6);
  CHECK(e.clearedAt != 0);
}

static const LabEvent *eventById(const std::string &id) {
  for (const LabEvent &e : events) {
    if (!id.empty() && id == e.id) return &e;
  }
  return nullptr;
}

static void mediumClosesItselfInTheRecord() {
  startMedium();
  const std::string id = controllerSnapshot().eventId;
  fake::mq2Mv = 600;
  run(70);
  CHECK(controllerSnapshot().safety == lab::SafetyState::Normal && !controllerSnapshot().canCheck);
  const LabEvent *e = eventById(id);
  CHECK(e != nullptr && e->stage == Stage::Dismissed && !e->high);
  CHECK(e != nullptr && e->confirmedAt > 1 && e->closedAt >= e->confirmedAt);
}

static void offlineMediumIsStillMediumInTheRecord() {
  fake::wallBase = 0;
  boot();
  startMedium();
  const std::string id = controllerSnapshot().eventId;
  fake::mq2Mv = 600;
  run(70);
  fake::wallBase = kMondayNine;
  run(2);
  const LabEvent *e = eventById(id);
  CHECK(e != nullptr && e->stage == Stage::Dismissed);
  CHECK(e != nullptr && e->occurredAt > 1 && e->confirmedAt == e->occurredAt);
}

static void deadSensorIsNeverSafe() {
  startAlarm();
  fake::mq2Mv = 0;
  run(120);
  const Status s = controllerSnapshot();
  // Never cleared by a dead sensor; a technician may still close it.
  CHECK(s.fault && s.safety == lab::SafetyState::Confirmed && s.canCheck);
}

static void faultClosesOnceAcrossRestart() {
  fake::mq2Mv = 0;
  run(20);
  CHECK(controllerSnapshot().fault && pending() == 1);
  boot();
  run(20);
  CHECK(pending() == 1);
  fake::mq2Mv = 600;
  run(50);
  LabEvent e;
  CHECK(controllerNextEvent(&e));
  CHECK(e.stage == Stage::Recovered && e.closedAt != 0);
  CHECK(saved.faultId[0] == '\0');
}

static void heatWorksWhileWarmingUp() {
  fake::tempC = 47;
  run(16);
  const Status s = controllerSnapshot();
  CHECK(s.warmingUp && s.safety == lab::SafetyState::Confirmed);
  LabEvent e;
  CHECK(controllerNextEvent(&e) && e.category == Category::Temperature);
}

static void classComesFromFlashWhenOffline() {
  WeekEntry entry;
  memset(&entry, 0, sizeof(entry));
  entry.day = 0;  // Monday
  entry.session.start = 9 * 60;
  entry.session.end = 11 * 60;
  lab::copyText(entry.session.id, "dcs1101", sizeof(entry.session.id));
  lab::copyText(entry.session.title, "DCS1101", sizeof(entry.session.title));
  controllerSetWeek(&entry, 1);
  run(3);
  boot();
  run(3);
  CHECK(!mainLight() && relay());  // O4: nobody is in yet
  CHECK(controllerSnapshot().reason[3] == lab::Reason::Timetable);
  run(16 * 60);  // nobody comes
  CHECK(!mainLight() && !relay());
  someoneIn(true);
  run(2);
  CHECK(mainLight() && relay());
}

static void buttonPressCountsOnce() {
  const int pin = BUTTON_PINS[1];
  fake::pins[pin] = HIGH;
  pollButtons();
  CHECK(pressed[1] == 0);  // one check could be contact bounce
  for (int i = 0; i < 50; i++) pollButtons();
  CHECK(pressed[1] == 1);
  fake::pins[pin] = LOW;
  for (int i = 0; i < 3; i++) pollButtons();
  fake::pins[pin] = HIGH;
  for (int i = 0; i < 3; i++) pollButtons();
  CHECK(pressed[1] == 2);
}

static void heldAtBootIsNotAPress() {
  fake::pins[BUTTON_PINS[2]] = HIGH;
  boot();
  run(2);
  CHECK(pressed[2] == 0);
}

static void failedFlashWriteIsRetried() {
  fake::flashBroken = true;
  startAlarm();
  CHECK(mainLight() && !relay());
  fake::flashBroken = false;
  run(2);
  boot();
  CHECK(controllerSnapshot().safety == lab::SafetyState::Normal);  // not yet ticked
  run(2);
  CHECK(controllerSnapshot().safety == lab::SafetyState::Confirmed);
}

static void longNamesAreCutBetweenCharacters() {
  char out[8];
  lab::copyText(out, "\xE6\x9D\x8E\xE6\x96\x87\xE5\x93\xB2", sizeof(out));  // three CJK characters
  CHECK(strlen(out) == 6);
  lab::copyText(out, "abcdefghij", sizeof(out));
  CHECK(strcmp(out, "abcdefg") == 0);
}

static void demoShortensOnlyAutomation() {
  someoneIn(true);
  run(3);
  CHECK(mainLight());
  CHECK(requestDemo(true, -1));
  someoneIn(false);
  run(30);
  CHECK(!mainLight() && !relay());  // 20 seconds instead of 15 minutes
  fake::mq2Mv = 2600;
  run(10);
  CHECK(controllerSnapshot().safety == lab::SafetyState::Normal);  // warm-up is still 180 s
  run(200);
  CHECK(controllerSnapshot().safety == lab::SafetyState::Confirmed);
}

// Strong gas is High after 5 seconds in demo mode, 30 otherwise.
static void demoShortensHighToFiveSeconds() {
  run(185);
  CHECK(requestDemo(true, -1));
  fake::mq2Mv = 2600;
  run(12);  // the median of five readings first
  CHECK(controllerSnapshot().level == lab::GasLevel::High);
  const LabEvent *e = findEvent(controllerSnapshot().eventId);
  CHECK(e != nullptr && e->high && e->demo);
}

static void withoutDemoHighTakesThirtySeconds() {
  run(185);
  fake::mq2Mv = 2600;
  run(25);
  CHECK(controllerSnapshot().level == lab::GasLevel::Medium);
  run(12);
  CHECK(controllerSnapshot().level == lab::GasLevel::High);
}

static void demoJumpsTheClock() {
  WeekEntry entry;
  memset(&entry, 0, sizeof(entry));
  entry.day = 0;
  entry.session.start = 14 * 60;
  entry.session.end = 16 * 60;
  lab::copyText(entry.session.id, "pm", sizeof(entry.session.id));
  controllerSetWeek(&entry, 1);
  run(3);
  CHECK(!mainLight() && !relay());
  CHECK(requestDemo(true, 14 * 60));
  run(5);
  CHECK(!mainLight() && relay());
  run(25);  // nobody comes
  CHECK(!relay());
}

static void demoStaysOnUntilStopped() {
  CHECK(requestDemo(true, -1));
  run(2);
  CHECK(controllerSnapshot().demo);
  run(30 * 60);
  CHECK(controllerSnapshot().demo);
  CHECK(requestDemo(false, -1));
  run(2);
  CHECK(!controllerSnapshot().demo);
}

static void noDemoDuringAnAlarm() {
  startAlarm();
  CHECK(!requestDemo(true, -1));
}

static void brokenDividerIsReported() {
  // Low is 1500 here: 1100 is ordinary air, 1470 is almost Low.
  lab::AutomationSettings s = lab::defaultSettings();
  s.smokeAlarmMv = 2000;
  controllerSetSettings(s);
  fake::mq2Mv = 1100;
  run(180 + 1800 + 10);
  CHECK(!(controllerProblems() & (1 << static_cast<int>(lab::Problem::SmokeHigh))));
  fake::mq2Mv = 1470;
  run(1800 + 10);
  CHECK(controllerProblems() & (1 << static_cast<int>(lab::Problem::SmokeHigh)));
  CHECK(controllerSnapshot().safety == lab::SafetyState::Normal);
}

static void silentSensorIsReported() {
  fake::tempC = NAN;
  run(130);
  CHECK(controllerProblems() == 1 << static_cast<int>(lab::Problem::TemperatureSilent));
  controllerProblemSaved(0);
  run(60);
  CHECK(controllerProblems() == 0);  // once, not every second
}

// Demo mode: a pulled sensor wire shows within the demonstration.
static void silentSensorIsQuickInDemo() {
  CHECK(requestDemo(true, -1));
  fake::tempC = NAN;
  run(5);
  CHECK(controllerProblems() == 0);
  run(6);
  CHECK(controllerProblems() == 1 << static_cast<int>(lab::Problem::TemperatureSilent));
  // The wire goes back in: the board will close the record by itself.
  const uint8_t dht = 1 << static_cast<int>(lab::Problem::TemperatureSilent);
  CHECK((controllerRecoveries() & dht) == 0);
  fake::tempC = 24.0f;
  run(4);
  CHECK(controllerRecoveries() & dht);
  controllerRecoverySaved(0);
  CHECK((controllerRecoveries() & dht) == 0);
}

// O3: during an alarm the lights stay as they were and a person may switch them.
static void lightsStayAcrossRestartWhileSuspected() {
  someoneIn(true);
  run(185);
  fake::mq2Mv = 800;
  run(12);
  CHECK(controllerSnapshot().safety == lab::SafetyState::Suspected);
  CHECK(mainLight());
  boot();
  CHECK(mainLight());
  CHECK(!relay());  // cooling is never switched back on by a restart
  fake::mq2Mv = 2600;
  run(230);
  CHECK(controllerSnapshot().safety == lab::SafetyState::Confirmed);
  CHECK(mainLight() && !relay());
}

static void restartDoesNotMakeLightsManual() {
  startAlarm();
  boot();
  run(2);
  CHECK(mainLight() && !controllerSnapshot().manual[0]);
  fake::mq2Mv = 600;
  run(260);
  CHECK(requestRoomCheck(controllerSnapshot().eventId, Outcome::Test, "Aina", CheckedHow::Person));
  run(2);
  CHECK(!controllerSnapshot().manual[0]);
}

static void handSwitchedLightsHoldAcrossRestart() {
  startAlarm();
  CHECK(requestSlot(0, true, false));  // somebody switches the main light off
  run(2);
  CHECK(!mainLight());
  boot();
  run(2);
  CHECK(!mainLight() && controllerSnapshot().manual[0]);
  CHECK(requestSlot(0, true, true));  // and on again
  run(2);
  CHECK(mainLight() && !relay());
  boot();
  run(2);
  CHECK(mainLight() && controllerSnapshot().manual[0]);
}

static void panelButtonSwitchesLightsInAnAlarm() {
  startAlarm();
  requestCycleLights();  // all on -> front only
  run(2);
  CHECK(!mainLight() && !relay());
  CHECK(fake::pins[OUTPUT_PINS[1]] == HIGH);
  CHECK(!requestToggleCooling());
}

static void lateArrivalAfterARestart() {
  lab::Session booking;
  memset(&booking, 0, sizeof(booking));
  booking.start = 9 * 60;
  booking.end = 11 * 60;
  booking.booking = true;
  lab::copyText(booking.id, "b2", sizeof(booking.id));
  controllerSetBookings(labDay(kMondayNine), &booking, 1);
  run(16 * 60);
  boot();
  someoneIn(true);
  run(2);
  CHECK(mainLight() && relay());
}

static void fitsInNvs() {
  // 20 KB NVS: four usable pages, less about 4 KB for Wi-Fi and radio data.
  const size_t all = sizeof(Saved) + sizeof(events) + sizeof(Setup) +
                     sizeof(week) + sizeof(Bookings);
  size_t largest = sizeof(week);
  if (sizeof(events) > largest) largest = sizeof(events);
  CHECK(all + largest < 12000);
  printf("flash: %u bytes stored, %u at most during a write\n", static_cast<unsigned>(all),
         static_cast<unsigned>(all + largest));
}

// A class cancelled for today is not today's: no cooling, no record.
static void cancelledClassIsLeftOutOfThatDayOnly() {
  boot();
  WeekEntry w[1];
  memset(w, 0, sizeof(w));
  const int32_t day = labDay(time(nullptr));
  w[0].day = static_cast<uint8_t>((day + 3) % 7);
  strcpy(w[0].session.id, "sch-1");
  strcpy(w[0].session.title, "EEE3013");
  w[0].session.start = 0;
  w[0].session.end = 1439;
  controllerSetWeek(w, 1);
  run(2);
  CHECK(todayCount == 1);
  char ids[1][32] = {"sch-1"};
  controllerSetCancelled(day, ids, 1);
  run(2);
  CHECK(todayCount == 0);
  // Cancelled for another day: today keeps it.
  controllerSetCancelled(day + 1, ids, 1);
  run(2);
  CHECK(todayCount == 1);
}

static void aShortPeakIsKept() {
  fresh();
  run(200);
  controllerTakePeak();
  const float usual = fake::tempC;
  fake::tempC = 35.4f;
  run(4);
  fake::tempC = usual;
  run(20);
  CHECK(controllerSnapshot().temperature < 35.0f);
  CHECK(controllerTakePeak().temperature > 35.0f);
}

static void everySecondIsKept() {
  fresh();
  run(400);
  static Second list[SECONDS_KEPT];
  CHECK(controllerSecondsAfter(0, list) == SECONDS_KEPT);  // the newest ones only
  const uint32_t from = list[SECONDS_KEPT - 1].at;
  run(60);
  const int count = controllerSecondsAfter(from, list);
  CHECK(count >= 59 && count <= 61);
  bool inARow = true;
  for (int i = 1; i < count; i++) inARow = inARow && list[i].at == list[i - 1].at + 1;
  CHECK(inARow);
  CHECK(list[0].at == from + 1);
  CHECK(list[0].smokeMv > 0 && list[0].humidity == 60);
}

static void noSecondsBeforeTheClockIsSet() {
  fresh();
  fake::wallBase = 0;
  boot();
  memset(seconds, 0, sizeof(seconds));
  run(30);
  static Second list[SECONDS_KEPT];
  CHECK(controllerSecondsAfter(0, list) == 0);
}

int main() {
  RUN(startsWithEverythingOff);
  RUN(aShortPeakIsKept);
  RUN(everySecondIsKept);
  RUN(noSecondsBeforeTheClockIsSet);
  RUN(cancelledClassIsLeftOutOfThatDayOnly);
  RUN(occupancySwitchesOn);
  RUN(smokeCutsCoolingAndKeepsLights);
  RUN(alarmSurvivesPowerCut);
  RUN(technicianClosesWhenTheAirIsBack);
  RUN(technicianClosesWhileStillHigh);
  RUN(nextAlarmIsANewEvent);
  RUN(mediumKeepsTheCooling);
  RUN(mediumBecomesHighAfterTenMinutes);
  RUN(technicianRaisesToHigh);
  RUN(closedAlarmSurvivesRestart);
  RUN(changeDuringUploadIsNotLost);
  RUN(offlineEventWaitsForTheClock);
  RUN(mediumClosesItselfInTheRecord);
  RUN(offlineMediumIsStillMediumInTheRecord);
  RUN(deadSensorIsNeverSafe);
  RUN(faultClosesOnceAcrossRestart);
  RUN(heatWorksWhileWarmingUp);
  RUN(classComesFromFlashWhenOffline);
  RUN(buttonPressCountsOnce);
  RUN(heldAtBootIsNotAPress);
  RUN(failedFlashWriteIsRetried);
  RUN(longNamesAreCutBetweenCharacters);
  RUN(demoShortensOnlyAutomation);
  RUN(demoShortensHighToFiveSeconds);
  RUN(withoutDemoHighTakesThirtySeconds);
  RUN(demoJumpsTheClock);
  RUN(demoStaysOnUntilStopped);
  RUN(noDemoDuringAnAlarm);
  RUN(brokenDividerIsReported);
  RUN(silentSensorIsReported);
  RUN(silentSensorIsQuickInDemo);
  RUN(lightsStayAcrossRestartWhileSuspected);
  RUN(restartDoesNotMakeLightsManual);
  RUN(handSwitchedLightsHoldAcrossRestart);
  RUN(panelButtonSwitchesLightsInAnAlarm);
  RUN(lateArrivalAfterARestart);
  RUN(fitsInNvs);
  printf("%d controller tests, %d checks, %d failures\n", tests, checks, failures);
  return failures == 0 ? 0 : 1;
}
