#include "controller.h"

#include <lab_dht11.h>
#include <Preferences.h>
#include <esp_system.h>
#include <esp_task_wdt.h>
#include <freertos/semphr.h>
#include <time.h>

#include "config.h"
#include "panel.h"

static_assert(sizeof(OUTPUT_PINS) / sizeof(OUTPUT_PINS[0]) == lab::kSlots,
              "one output pin for each slot");

namespace {

// What must survive a power cut. The magic number changes with the layout.
const uint32_t STORE_MAGIC = 0x4C414238;  // 8: Low, Medium and High

struct Saved {
  uint32_t magic;
  lab::SafetySnapshot safety;
  // From suspicion until the room check the lights are held, so a restart
  // must bring back both their state and who set it.
  uint8_t lightsOn;
  uint8_t lightsManual;
  char eventId[32];
  char faultId[32];
  // Closed by a technician while the reading was still high: who did it.
  char pausedBy[40];
};

// Separate records: NVS is 20 KB and needs room for a second copy of whatever
// it rewrites.
struct Setup {
  uint32_t magic;
  DeviceInfo devices[lab::kSlots];
  lab::AutomationSettings settings;
};

struct Bookings {
  uint32_t magic;
  int32_t day;
  int count;
  lab::Session list[MAX_BOOKINGS];
};

SemaphoreHandle_t stateLock;  // held only for moments, never across I/O
Preferences store;
// Read with a time limit, so a loose wire cannot restart the board.
Dht11 dht(PIN_DHT);

lab::Safety safety;
lab::Automation automation;
lab::Median5 smokeMedian;
lab::Monitor monitor;
uint8_t problems = 0;
uint8_t recoveries = 0;
uint32_t demoUntil = 0;  // in uptime seconds; 0: off
uint32_t demoFrom = 0;
int16_t demoStart = -1;

Status status;
Saved saved;
Saved savedOnFlash;
Setup setup_;
WeekEntry week[MAX_WEEK];
int weekCount = 0;
Bookings booked;
LabEvent events[MAX_EVENTS];

lab::Session today[lab::kMaxSessions];
int todayCount = 0;
int32_t cancelledDay = -1;
char cancelledIds[MAX_CANCELLED][32];
int cancelledCount = 0;

bool cancelledToday(int32_t day, const char *id) {
  if (day != cancelledDay || id[0] == '\0') return false;
  for (int i = 0; i < cancelledCount; i++) {
    if (strcmp(cancelledIds[i], id) == 0) return true;
  }
  return false;
}
int32_t todayDay = -1;
bool todayStale = true;

bool eventsChanged = false;
bool setupChanged = false, weekChanged = false, bookedChanged = false;
bool photoWanted = false;
bool motionSinceTick = false;
Peak peak = {NAN, -1};
Second seconds[SECONDS_KEPT];  // a ring; the newest is before secondsNext
int secondsNext = 0;
bool tickWanted = true;
uint32_t bootedAt = 0;
// Events that began before the clock was set, with when that was.
uint32_t eventUptime[MAX_EVENTS];

struct Guard {
  Guard() { xSemaphoreTake(stateLock, portMAX_DELAY); }
  ~Guard() { xSemaphoreGive(stateLock); }
};

uint32_t uptimeSeconds() { return static_cast<uint32_t>(esp_timer_get_time() / 1000000ULL); }

using lab::copyText;

void writeOutputs() {
  for (int i = 0; i < lab::kSlots; i++) {
    digitalWrite(OUTPUT_PINS[i], automation.on(i) ? HIGH : LOW);
  }
}

uint32_t epochNow() { return clockIsSet() ? static_cast<uint32_t>(time(nullptr)) : 0; }

// --- Events -----------------------------------------------------------------

LabEvent *findEvent(const char *id) {
  if (id[0] == '\0') return nullptr;
  for (int i = 0; i < MAX_EVENTS; i++) {
    if (strcmp(events[i].id, id) == 0) return &events[i];
  }
  return nullptr;
}

void touchEvent(LabEvent *event) {
  event->dirty = true;
  event->revision++;
  eventsChanged = true;
}

LabEvent *newEvent(Category category, Stage stage, char idOut[32]) {
  int chosen = -1;
  // A free place, else the oldest one the cloud already has, else the oldest.
  for (int pass = 0; pass < 3 && chosen < 0; pass++) {
    for (int i = 0; i < MAX_EVENTS; i++) {
      const LabEvent &e = events[i];
      if (pass == 0 && e.id[0] != '\0') continue;
      if (e.id[0] != '\0' &&
          (strcmp(e.id, saved.eventId) == 0 || strcmp(e.id, saved.faultId) == 0)) {
        continue;
      }
      if (pass == 1 && e.dirty) continue;
      if (chosen < 0 || e.occurredAt < events[chosen].occurredAt) chosen = i;
    }
  }
  LabEvent *event = &events[chosen];
  memset(event, 0, sizeof(*event));
  snprintf(event->id, sizeof(event->id), "evt-%lu-%06lx", static_cast<unsigned long>(epochNow()),
           static_cast<unsigned long>(esp_random() & 0xFFFFFF));
  event->category = category;
  event->stage = stage;
  event->causes = safety.causes();
  event->smokeMv = status.smokeMv;
  event->temperature = status.temperature;
  event->occurredAt = epochNow();
  event->demo = demoUntil != 0;
  eventUptime[chosen] = uptimeSeconds();
  copyText(idOut, event->id, 32);
  touchEvent(event);
  return event;
}

LabEvent *currentEvent(Stage ifMissing) {
  LabEvent *event = findEvent(saved.eventId);
  if (event != nullptr) return event;
  return newEvent(safety.causes() == lab::kCauseHeat ? Category::Temperature : Category::Safety,
                  ifMissing, saved.eventId);
}

void handleEvents(uint16_t changes) {
  if (changes == lab::kEventNone) return;
  const uint32_t now = epochNow();

  if (changes & lab::kEventSuspected) {
    newEvent(Category::Safety, Stage::Suspected, saved.eventId);
    photoWanted = true;
  }
  if (changes & (lab::kEventConfirmed | lab::kEventRelapsed)) {
    LabEvent *event = currentEvent(Stage::Confirmed);
    event->stage = Stage::Confirmed;
    event->causes = safety.causes();
    // 1: before the clock was set; fillEventTimes() puts the real time in.
    if (event->confirmedAt == 0) event->confirmedAt = now ? now : 1;
    event->clearedAt = 0;
    touchEvent(event);
    photoWanted = true;
  }
  if (changes & lab::kEventCauseAdded) {
    LabEvent *event = currentEvent(Stage::Confirmed);
    event->causes = safety.causes();
    touchEvent(event);
  }
  if (changes & lab::kEventEscalated) {
    LabEvent *event = currentEvent(Stage::Confirmed);
    event->high = true;
    event->causes = safety.causes();
    touchEvent(event);
    photoWanted = true;
  }
  if (changes & lab::kEventCleared) {
    LabEvent *event = currentEvent(Stage::Clear);
    event->stage = Stage::Clear;
    event->clearedAt = now;
    touchEvent(event);
  }
  if (changes & lab::kEventDismissed) {
    LabEvent *event = findEvent(saved.eventId);
    if (event != nullptr) {
      event->stage = Stage::Dismissed;
      event->closedAt = now;
      touchEvent(event);
    }
    saved.eventId[0] = '\0';
  }
  // A fault left open by the last start-up carries on as the same event.
  if ((changes & lab::kEventFaultStarted) && findEvent(saved.faultId) == nullptr) {
    newEvent(Category::Connectivity, Stage::Fault, saved.faultId);
  }
  if (changes & lab::kEventFaultEnded) {
    LabEvent *event = findEvent(saved.faultId);
    if (event != nullptr) {
      event->stage = Stage::Recovered;
      event->closedAt = now;
      touchEvent(event);
    }
    saved.faultId[0] = '\0';
  }
  status.revision++;
}

void closeStaleFault() {
  if (saved.faultId[0] == '\0' || safety.fault() || uptimeSeconds() - bootedAt < 30) return;
  if (status.smokeMv < lab::kSensorLowMv || status.smokeMv > lab::kSensorHighMv) return;
  handleEvents(lab::kEventFaultEnded);
}

// Events that began before the clock was set get their real time once it is.
void fillEventTimes() {
  const uint32_t now = epochNow();
  if (now == 0) return;
  for (int i = 0; i < MAX_EVENTS; i++) {
    LabEvent &e = events[i];
    if (e.id[0] == '\0') continue;
    if (e.occurredAt == 0) {
      e.occurredAt = eventUptime[i] ? now - (uptimeSeconds() - eventUptime[i]) : now;
      touchEvent(&e);
    }
    if (e.confirmedAt == 1) {
      e.confirmedAt = e.occurredAt;
      touchEvent(&e);
    }
    const bool closed = e.stage == Stage::Dismissed || e.stage == Stage::Checked ||
                        e.stage == Stage::Recovered;
    if (closed && e.closedAt == 0) {
      e.closedAt = now;
      touchEvent(&e);
    } else if (e.stage == Stage::Clear && e.clearedAt == 0) {
      e.clearedAt = now;
      touchEvent(&e);
    }
  }
}

// --- Today's classes and bookings -------------------------------------------

void buildToday(int32_t day) {
  todayDay = day;
  todayStale = false;
  todayCount = 0;
  if (day < 0) return;
  const int weekday = (day + 3) % 7;  // 1 Jan 1970 was a Thursday
  for (int i = 0; i < weekCount && todayCount < lab::kMaxSessions; i++) {
    if (week[i].day != weekday || cancelledToday(day, week[i].session.id)) continue;
    today[todayCount++] = week[i].session;
  }
  if (booked.day != day) return;
  for (int i = 0; i < booked.count && todayCount < lab::kMaxSessions; i++) {
    today[todayCount++] = booked.list[i];
  }
}

// --- The decision, once a second and after every request --------------------

void decide() {
  lab::AutomationInput input;
  memset(&input, 0, sizeof(input));
  input.nowSeconds = uptimeSeconds();
  input.day = -1;
  input.minute = -1;
  if (clockIsSet()) {
    const time_t now = time(nullptr);
    input.day = labDay(now);
    input.minute = labMinute(now);
  }
  if (demoUntil != 0 && input.nowSeconds >= demoUntil) {
    demoUntil = 0;
    status.revision++;
  }
  status.demo = demoUntil != 0;
  status.demoSecondsLeft = status.demo ? demoUntil - input.nowSeconds : 0;
  status.demoMinute = -1;
  if (status.demo) {
    input.waitSeconds = DEMO_WAIT_S;
    input.vacancySeconds = DEMO_VACANCY_S;
    if (demoStart >= 0 && input.minute >= 0) {
      const uint32_t minute = demoStart + (input.nowSeconds - demoFrom) / 60;
      input.minute = static_cast<int16_t>(minute > 1439 ? 1439 : minute);
      status.demoMinute = input.minute;
    }
  }
  if (todayStale || input.day != todayDay) buildToday(input.day);
  input.occupied = status.occupied;
  // Cooling goes off at High only.
  input.alarm = safety.high();
  input.sessions = today;
  input.sessionCount = todayCount;

  // Cooling goes off when nobody comes; who came is no longer recorded.
  automation.tick(input);
  writeOutputs();

  if (safety.state() != lab::SafetyState::Paused) saved.pausedBy[0] = '\0';
  bool changed = status.safety != safety.state() || status.causes != safety.causes() ||
                 status.fault != safety.fault() || status.warmingUp != safety.warmingUp() ||
                 status.level != safety.level() ||
                 status.canCheck != safety.canCheckRoom() ||
                 status.canRaise != safety.canEscalate() ||
                 strcmp(status.pausedBy, saved.pausedBy) != 0 ||
                 strcmp(status.eventId, saved.eventId) != 0;
  status.safety = safety.state();
  status.causes = safety.causes();
  status.fault = safety.fault();
  status.warmingUp = safety.warmingUp();
  status.level = safety.level();
  status.canCheck = safety.canCheckRoom();
  status.canRaise = safety.canEscalate();
  copyText(status.pausedBy, saved.pausedBy, sizeof(status.pausedBy));
  copyText(status.eventId, saved.eventId, sizeof(status.eventId));

  saved.lightsOn = saved.lightsManual = 0;
  for (int i = 0; i < lab::kSlots; i++) {
    // A reason moving between "waiting" and "occupancy" is not worth an upload.
    changed = changed || status.on[i] != automation.on(i) ||
              status.manual[i] != automation.manual(i) || status.kind[i] != automation.kind(i);
    status.on[i] = automation.on(i);
    status.manual[i] = automation.manual(i);
    status.kind[i] = automation.kind(i);
    status.reason[i] = automation.reason(i);
    copyText(status.names[i], setup_.devices[i].name, sizeof(status.names[i]));
    // Only worth flash wear while the lights are being held.
    if (safety.state() != lab::SafetyState::Normal && status.kind[i] == lab::Kind::Light) {
      if (status.on[i]) saved.lightsOn |= 1 << i;
      if (status.manual[i]) saved.lightsManual |= 1 << i;
    }
  }
  saved.safety = safety.snapshot();
  lab::scheduleLine(today, todayCount, input.minute, status.scheduleLine);
  if (changed) status.revision++;
}

// --- Storage ----------------------------------------------------------------

void defaultSetup() {
  memset(&setup_, 0, sizeof(setup_));
  setup_.magic = STORE_MAGIC;
  setup_.settings = lab::defaultSettings();
  const char *names[] = {"Main", "Front", "Rear", "Cooling", ""};
  for (int i = 0; i < lab::kSlots; i++) {
    setup_.devices[i].kind =
        i < 3 ? lab::Kind::Light : (i == 3 ? lab::Kind::Cooling : lab::Kind::None);
    copyText(setup_.devices[i].name, names[i], sizeof(setup_.devices[i].name));
  }
}

void noBookings() {
  memset(&booked, 0, sizeof(booked));
  booked.magic = STORE_MAGIC;
  booked.day = -1;
}

void load() {
  store.begin("lab", false);

  memset(&saved, 0, sizeof(saved));
  if (store.getBytesLength("safety") == sizeof(saved)) store.getBytes("safety", &saved, sizeof(saved));
  if (saved.magic != STORE_MAGIC) {
    memset(&saved, 0, sizeof(saved));
    saved.magic = STORE_MAGIC;
  }
  memcpy(&savedOnFlash, &saved, sizeof(saved));

  defaultSetup();
  if (store.getBytesLength("setup") == sizeof(setup_)) {
    store.getBytes("setup", &setup_, sizeof(setup_));
    if (setup_.magic != STORE_MAGIC) defaultSetup();
  }
  memset(week, 0, sizeof(week));
  const size_t weekBytes = store.getBytesLength("week");
  if (weekBytes > 0 && weekBytes <= sizeof(week) && weekBytes % sizeof(WeekEntry) == 0) {
    store.getBytes("week", week, weekBytes);
    weekCount = weekBytes / sizeof(WeekEntry);
  }
  noBookings();
  if (store.getBytesLength("booked") == sizeof(booked)) {
    store.getBytes("booked", &booked, sizeof(booked));
    if (booked.magic != STORE_MAGIC || booked.count < 0 || booked.count > MAX_BOOKINGS) {
      noBookings();
    }
  }
  memset(events, 0, sizeof(events));
  if (store.getBytesLength("events") == sizeof(events)) store.getBytes("events", events, sizeof(events));

  automation.setSettings(setup_.settings);
  safety.setLevels({setup_.settings.smokeAlarmMv, setup_.settings.heatAlarmC});
  for (int i = 0; i < lab::kSlots; i++) automation.setKind(i, setup_.devices[i].kind);

  safety.restore(saved.safety);
  if (safety.state() != lab::SafetyState::Normal) {
    // Put the lights back as they were held. Cooling is left off.
    for (int i = 0; i < lab::kSlots; i++) {
      if (automation.kind(i) != lab::Kind::Light) continue;
      automation.setManual(i, saved.lightsOn & (1 << i), uptimeSeconds());
      // Keeps the state, but not as a person's choice, unless it was one.
      if (!(saved.lightsManual & (1 << i))) automation.setAutomatic(i);
    }
  }
  if (safety.high()) {
    automation.setAlarm(true);
    Serial.println("An alarm from before the restart is still active");
  }
}

// Writes whatever changed, outside the lock. Static copies: too big for the
// task's stack. A failed write is tried again a minute later, except the
// safety state, which is tried every second.
void persist() {
  static Saved savedCopy;
  static LabEvent eventsCopy[MAX_EVENTS];
  static Setup setupCopy;
  static WeekEntry weekCopy[MAX_WEEK];
  static Bookings bookedCopy;
  static uint32_t failedAt = 0;

  const bool waiting = failedAt != 0 && millis() - failedAt < 60000;
  bool doSaved, doEvents, doSetup, doWeek, doBooked;
  int weekCopyCount;
  {
    Guard guard;
    doSaved = memcmp(&saved, &savedOnFlash, sizeof(saved)) != 0;
    doEvents = !waiting && eventsChanged;
    doSetup = !waiting && setupChanged;
    doWeek = !waiting && weekChanged;
    doBooked = !waiting && bookedChanged;
    if (doSaved) {
      memcpy(&savedCopy, &saved, sizeof(saved));
      memcpy(&savedOnFlash, &saved, sizeof(saved));
    }
    if (doEvents) memcpy(eventsCopy, events, sizeof(events));
    if (doSetup) memcpy(&setupCopy, &setup_, sizeof(setup_));
    if (doWeek) memcpy(weekCopy, week, sizeof(week));
    weekCopyCount = weekCount;
    if (doBooked) memcpy(&bookedCopy, &booked, sizeof(booked));
    if (!waiting) eventsChanged = setupChanged = weekChanged = bookedChanged = false;
  }
  if (!(doSaved || doEvents || doSetup || doWeek || doBooked)) return;

  if (doSaved) doSaved = store.putBytes("safety", &savedCopy, sizeof(savedCopy)) == 0;
  if (doEvents) doEvents = store.putBytes("events", eventsCopy, sizeof(eventsCopy)) == 0;
  if (doSetup) doSetup = store.putBytes("setup", &setupCopy, sizeof(setupCopy)) == 0;
  if (doWeek) {
    const size_t bytes = weekCopyCount * sizeof(WeekEntry);
    if (bytes == 0) {
      store.remove("week");
      doWeek = false;
    } else {
      doWeek = store.putBytes("week", weekCopy, bytes) == 0;
    }
  }
  if (doBooked) doBooked = store.putBytes("booked", &bookedCopy, sizeof(bookedCopy)) == 0;

  // What is still true failed.
  if (!(doSaved || doEvents || doSetup || doWeek || doBooked)) {
    if (!waiting) failedAt = 0;
    return;
  }
  Guard guard;
  if (doSaved) memset(&savedOnFlash, 0xFF, sizeof(savedOnFlash));
  eventsChanged |= doEvents;
  setupChanged |= doSetup;
  weekChanged |= doWeek;
  bookedChanged |= doBooked;
  failedAt = millis() | 1;
  Serial.println("Could not save to flash");
}

// --- The task ---------------------------------------------------------------

int readSmokeMv() {
  long total = 0;
  for (int i = 0; i < 16; i++) {
    total += analogReadMilliVolts(PIN_MQ2);
    delayMicroseconds(500);
  }
  return static_cast<int>(total / 16) * 2;  // undo the divider
}

bool down[BUTTON_COUNT] = {};

void pollButtons() {
  static uint8_t steady[BUTTON_COUNT] = {};
  for (int i = 0; i < BUTTON_COUNT; i++) {
    const bool level = digitalRead(BUTTON_PINS[i]) == HIGH;
    if (level == down[i]) {
      steady[i] = 0;
      continue;
    }
    // Two checks in a row (40 ms) ignores the contacts bouncing.
    if (++steady[i] < 2) continue;
    steady[i] = 0;
    down[i] = level;
    if (level) panelButton(i);
  }
}

// One line on the serial port whenever the radar changes.
void logPresence(bool motion, bool present) {
  static bool lastMotion = false, lastPresent = false, first = true;
  if (first || present != lastPresent) Serial.println(present ? "Radar: someone" : "Radar: nobody");
  lastMotion = motion;
  lastPresent = present;
  first = false;
}

// One line whenever a light or the cooling switches, or its reason changes.
void logOutputs() {
  static int8_t last[lab::kSlots];
  static bool first = true;
  for (int i = 0; i < lab::kSlots; i++) {
    if (status.kind[i] == lab::Kind::None) continue;
    const int8_t now = static_cast<int8_t>(static_cast<int>(status.reason[i]) * 2 + (status.on[i] ? 1 : 0));
    if (!first && now == last[i]) continue;
    last[i] = now;
    Serial.printf("Output %d: %s, %s\n", i + 1, status.on[i] ? "on" : "off",
                  lab::reasonName(status.reason[i]));
  }
  first = false;
}

// One line a second for gas tests, ready for a spreadsheet:
// Gas,<seconds since start>,<this reading>,<median used>,<state>
void logGas(uint32_t now, int raw) {
  static const char *const names[] = {"normal", "suspected", "confirmed", "clear", "paused"};
  const uint8_t state = static_cast<uint8_t>(status.safety);
  Serial.printf("Gas,%lu,%d,%d,%s\n", static_cast<unsigned long>(now / 1000), raw,
                status.smokeMv,
                safety.warmingUp() ? "warming" : (state < 5 ? names[state] : "?"));
}

// This second's readings, for the history and the day's highest.
void keepSecond() {
  if (!(peak.temperature >= status.temperature) && !isnan(status.temperature)) {
    peak.temperature = status.temperature;
  }
  // A cold gas sensor reads high; that is not gas.
  const bool warm = !safety.warmingUp();
  if (warm && status.smokeMv > peak.smokeMv) peak.smokeMv = status.smokeMv;

  if (!clockIsSet()) return;
  const uint32_t at = static_cast<uint32_t>(time(nullptr));
  const Second &newest = seconds[(secondsNext + SECONDS_KEPT - 1) % SECONDS_KEPT];
  if (newest.at == at) return;
  if (newest.at > at) memset(seconds, 0, sizeof(seconds));  // the clock went back
  Second &s = seconds[secondsNext];
  secondsNext = (secondsNext + 1) % SECONDS_KEPT;
  s.at = at;
  s.temperature = isnan(status.temperature) ? NO_READING
                                            : static_cast<int16_t>(lroundf(status.temperature * 10));
  s.humidity = isnan(status.humidity) ? NO_READING : static_cast<int16_t>(lroundf(status.humidity));
  s.smokeMv = warm ? static_cast<int16_t>(status.smokeMv) : NO_READING;
  s.present = status.present;
}

void controlTask(void *) {
  esp_task_wdt_add(nullptr);
  // A button held or stuck at start-up is not a press.
  for (int i = 0; i < BUTTON_COUNT; i++) down[i] = digitalRead(BUTTON_PINS[i]) == HIGH;
  uint32_t lastSecond = millis() - SAFETY_EVERY_MS;
  uint32_t lastDht = millis() - DHT_EVERY_MS;
  for (;;) {
    esp_task_wdt_reset();
    pollButtons();

    const uint32_t now = millis();
    if (now - lastSecond >= SAFETY_EVERY_MS) {
      // On the beat, so 60 seconds give 60 readings; after a long wait, afresh.
      lastSecond = now - lastSecond < 2 * SAFETY_EVERY_MS ? lastSecond + SAFETY_EVERY_MS : now;
      float temperature = NAN, humidity = NAN;
      const bool readDht = now - lastDht >= DHT_EVERY_MS;
      if (readDht) {
        lastDht = now;
        float t, h;
        if (dht.read(t, h)) {
          temperature = t;
          humidity = h;
        }
      }
      const int raw = readSmokeMv();
      const bool present = digitalRead(PIN_RADAR) == HIGH;
      {
        Guard guard;
        status.smokeMv = smokeMedian.add(raw);
        if (readDht) {
          status.temperature = temperature;
          status.humidity = humidity;
        }
        status.motion = motionSinceTick;
        status.present = present;
        keepSecond();
        status.occupied = present;
        motionSinceTick = false;
        handleEvents(safety.update(now, status.smokeMv, status.temperature,
                                   demoUntil != 0 ? DEMO_HIGH_MS : lab::kHighAfterMs));
        closeStaleFault();
        problems |= monitor.update(now, status.temperature, status.smokeMv, safety,
                                   demoUntil != 0 ? DEMO_SILENT_MS : lab::kSilentMs);
        recoveries |= monitor.ended();
        fillEventTimes();
        tickWanted = false;
        decide();
      }
      logPresence(status.motion, present);
      logOutputs();
      logGas(now, raw);
      persist();
    } else {
      bool changed = false;
      {
        Guard guard;
        if (tickWanted) {
          tickWanted = false;
          decide();
          changed = true;
        }
      }
      if (changed) persist();
    }
    vTaskDelay(pdMS_TO_TICKS(20));
  }
}

}  // namespace

// --- Public -----------------------------------------------------------------

bool clockIsSet() { return time(nullptr) > CLOCK_IS_SET_AFTER; }

int32_t labDay(time_t utc) { return static_cast<int32_t>((utc + LAB_UTC_OFFSET_S) / 86400); }

int16_t labMinute(time_t utc) {
  return static_cast<int16_t>(((utc + LAB_UTC_OFFSET_S) % 86400) / 60);
}

void formatDay(int32_t day, char out[11]) {
  const time_t t = static_cast<time_t>(day) * 86400;
  struct tm parts;
  gmtime_r(&t, &parts);
  strftime(out, 11, "%Y-%m-%d", &parts);
}

void outputsBegin() {
  for (int pin : OUTPUT_PINS) {
    digitalWrite(pin, LOW);
    pinMode(pin, OUTPUT);
    digitalWrite(pin, LOW);
  }
}

void controllerBegin() {
  stateLock = xSemaphoreCreateMutex();
  memset(&status, 0, sizeof(status));
  memset(eventUptime, 0, sizeof(eventUptime));
  status.temperature = status.humidity = NAN;
  bootedAt = uptimeSeconds();

  pinMode(PIN_RADAR, INPUT_PULLDOWN);
  for (int pin : BUTTON_PINS) pinMode(pin, INPUT_PULLDOWN);
  analogSetPinAttenuation(PIN_MQ2, ADC_11db);
  dht.begin();

  load();
  safety.begin(millis());
  writeOutputs();

  esp_task_wdt_init(WATCHDOG_SECONDS, true);
  // Core 0, above everything else of ours, so the network cannot delay it.
  xTaskCreatePinnedToCore(controlTask, "control", 8192, nullptr, 3, nullptr, 0);
}

Status controllerSnapshot() {
  Guard guard;
  Status copy = status;
  for (int i = 0; i < lab::kSlots; i++) copy.holdLeft[i] = automation.holdLeft(i, uptimeSeconds());
  return copy;
}

Peak controllerTakePeak() {
  Guard guard;
  const Peak taken = peak;
  peak = {NAN, -1};
  return taken;
}

int controllerSecondsAfter(uint32_t after, Second out[SECONDS_KEPT]) {
  Guard guard;
  int count = 0;
  for (int i = 0; i < SECONDS_KEPT; i++) {
    const Second &s = seconds[(secondsNext + i) % SECONDS_KEPT];
    if (s.at > after) out[count++] = s;
  }
  return count;
}

bool requestSlot(int slot, bool manual, bool on, uint32_t holdSeconds) {
  Guard guard;
  if (automation.kind(slot) == lab::Kind::None) return false;
  if (manual) {
    if (!automation.setManual(slot, on, uptimeSeconds(), holdSeconds)) return false;
  } else {
    automation.setAutomatic(slot);
  }
  tickWanted = true;
  status.revision++;
  return true;
}

void requestAllAutomatic() {
  Guard guard;
  automation.allAutomatic();
  tickWanted = true;
  status.revision++;
}

bool requestDemo(bool on, int16_t minute) {
  Guard guard;
  if (on && (safety.alarmActive() || minute < -1 || minute > 1439)) return false;
  demoUntil = on ? uptimeSeconds() + DEMO_LASTS_S : 0;
  demoFrom = uptimeSeconds();
  demoStart = on ? minute : -1;
  tickWanted = true;
  status.revision++;
  return true;
}

uint8_t controllerProblems() {
  Guard guard;
  return problems;
}

void controllerProblemSaved(int problem) {
  Guard guard;
  problems &= ~(1 << problem);
}

uint8_t controllerRecoveries() {
  Guard guard;
  return recoveries;
}

void controllerRecoverySaved(int problem) {
  Guard guard;
  recoveries &= ~(1 << problem);
}

void requestCycleLights() {
  Guard guard;
  automation.cycleLights(uptimeSeconds());
  tickWanted = true;
  status.revision++;
}

bool requestToggleCooling() {
  Guard guard;
  if (!automation.toggleCooling(uptimeSeconds())) return false;
  tickWanted = true;
  status.revision++;
  return true;
}

bool requestRoomCheck(const char *eventId, Outcome outcome, const char *by, CheckedHow how) {
  Guard guard;
  // How it was checked is no longer asked (simpler flow, 2026-12-21).
  if (outcome == Outcome::None || eventId[0] == '\0' || strcmp(eventId, saved.eventId) != 0) {
    return false;
  }
  const uint16_t changes = safety.checkRoom();
  if (!(changes & lab::kEventChecked)) return false;  // no alarm
  LabEvent *event = findEvent(saved.eventId);
  if (event != nullptr) {
    event->stage = Stage::Checked;
    event->outcome = outcome;
    event->how = how;
    event->closedAt = epochNow();
    copyText(event->checkedBy, by, sizeof(event->checkedBy));
    touchEvent(event);
  }
  saved.eventId[0] = '\0';
  // Still high: watched quietly; the app says who closed it.
  if (changes & lab::kEventPaused) copyText(saved.pausedBy, by, sizeof(saved.pausedBy));
  tickWanted = true;
  status.revision++;
  return true;
}

bool requestRaiseHigh(const char *eventId, const char *by, CheckedHow how) {
  Guard guard;
  if (eventId[0] == '\0' || strcmp(eventId, saved.eventId) != 0) {
    return false;
  }
  if (safety.escalate() != lab::kEventEscalated) return false;  // no alarm, or High already
  LabEvent *event = currentEvent(Stage::Confirmed);
  event->high = true;
  event->how = how;
  copyText(event->raisedBy, by, sizeof(event->raisedBy));
  touchEvent(event);
  photoWanted = true;
  tickWanted = true;
  status.revision++;
  return true;
}

void controllerSetDevices(const DeviceInfo devices[lab::kSlots]) {
  Guard guard;
  if (memcmp(setup_.devices, devices, sizeof(setup_.devices)) == 0) return;
  memcpy(setup_.devices, devices, sizeof(setup_.devices));
  for (int i = 0; i < lab::kSlots; i++) automation.setKind(i, devices[i].kind);
  setupChanged = tickWanted = true;
}

void controllerSetSettings(const lab::AutomationSettings &settings) {
  Guard guard;
  if (memcmp(&setup_.settings, &settings, sizeof(settings)) == 0) return;
  setup_.settings = settings;
  automation.setSettings(settings);
  safety.setLevels({settings.smokeAlarmMv, settings.heatAlarmC});
  setupChanged = tickWanted = true;
}

void controllerSetWeek(const WeekEntry *entries, int count) {
  Guard guard;
  count = constrain(count, 0, MAX_WEEK);
  if (weekCount == count && memcmp(week, entries, count * sizeof(WeekEntry)) == 0) return;
  memset(week, 0, sizeof(week));
  memcpy(week, entries, count * sizeof(WeekEntry));
  weekCount = count;
  weekChanged = todayStale = tickWanted = true;
}

void controllerSetCancelled(int32_t day, const char ids[][32], int count) {
  Guard guard;
  count = constrain(count, 0, MAX_CANCELLED);
  if (day == cancelledDay && count == cancelledCount &&
      memcmp(cancelledIds, ids, count * sizeof(cancelledIds[0])) == 0) {
    return;
  }
  cancelledDay = day;
  cancelledCount = count;
  memset(cancelledIds, 0, sizeof(cancelledIds));
  memcpy(cancelledIds, ids, count * sizeof(cancelledIds[0]));
  todayStale = tickWanted = true;
}

void controllerSetBookings(int32_t day, const lab::Session *bookings, int count) {
  Guard guard;
  count = constrain(count, 0, MAX_BOOKINGS);
  if (booked.day == day && booked.count == count &&
      memcmp(booked.list, bookings, count * sizeof(lab::Session)) == 0) {
    return;
  }
  memset(booked.list, 0, sizeof(booked.list));
  memcpy(booked.list, bookings, count * sizeof(lab::Session));
  booked.day = day;
  booked.count = count;
  bookedChanged = todayStale = tickWanted = true;
}

bool controllerNextEvent(LabEvent *out) {
  Guard guard;
  const LabEvent *next = nullptr;
  for (const LabEvent &e : events) {
    if (e.id[0] == '\0' || !e.dirty || e.occurredAt == 0) continue;
    // An alarm that is on now goes before any backlog.
    if (strcmp(e.id, saved.eventId) == 0) {
      next = &e;
      break;
    }
    if (next == nullptr || e.occurredAt < next->occurredAt) next = &e;
  }
  if (next == nullptr) return false;
  *out = *next;
  return true;
}

void controllerEventSaved(const LabEvent &sent) {
  Guard guard;
  LabEvent *event = findEvent(sent.id);
  if (event == nullptr) return;
  event->created = true;
  // Only clean if nothing changed while it was being sent.
  if (event->revision == sent.revision) event->dirty = false;
  eventsChanged = true;
}

bool controllerTakePhotoRequest() {
  Guard guard;
  const bool wanted = photoWanted;
  photoWanted = false;
  return wanted;
}
