// What the board sends to Firestore, and what it makes of the answers.
// The field lists are the ones in the app repository's firestore.rules and
// docs/data-contract.md. Nothing here reaches the network.
#include "fake_cloud.h"

#include "../../src/cloud.cpp"

#include <algorithm>
#include <set>

namespace fake {
uint64_t ms = 100000;
uint64_t bootMs = 0;
time_t wallBase = 1795395600;
int pins[50];
int mq2Mv = 600;
float tempC = 25;
uint64_t stopAt = ~0ULL;
std::map<std::string, std::vector<uint8_t>> flash;
bool flashBroken = false;
std::vector<Sent> sent;
std::function<int(const Sent &, std::string *)> server;
bool online = true;
}  // namespace fake
FakePrinter CloudSerial;
FakeWiFi WiFi;

// --- The controller, recorded -----------------------------------------------

static Status board;
static std::vector<std::string> asked;
static std::vector<WeekEntry> weekGot;
static std::vector<lab::Session> bookingsGot;
static DeviceInfo devicesGot[lab::kSlots];
static int devicesSet = 0, bookingsSet = 0;

bool clockIsSet() { return true; }
int32_t labDay(time_t t) { return static_cast<int32_t>((t + 8 * 3600) / 86400); }
int16_t labMinute(time_t t) { return static_cast<int16_t>(((t + 8 * 3600) % 86400) / 60); }
void formatDay(int32_t, char out[11]) { strcpy(out, "2026-11-23"); }
Status controllerSnapshot() { return board; }
bool requestSlot(int slot, bool manual, bool on) {
  char line[40];
  snprintf(line, sizeof(line), "slot%d %s %s", slot + 1, manual ? "manual" : "auto", on ? "on" : "off");
  asked.push_back(line);
  return true;
}
void requestAllAutomatic() { asked.push_back("allAuto"); }
bool requestRoomCheck(const char *id, Outcome o, const char *by) {
  asked.push_back(std::string("check ") + id + " " + (o == Outcome::Test ? "test" : "other") + " " + by);
  return true;
}
bool requestDemo(bool on, int16_t minute) {
  asked.push_back(std::string("demo ") + (on ? "on " : "off ") + std::to_string(minute));
  return true;
}
uint8_t controllerProblems() { return 0; }
void controllerProblemSaved(int) {}
uint8_t controllerRecoveries() { return 0; }
void controllerRecoverySaved(int) {}
void controllerSetDevices(const DeviceInfo d[lab::kSlots]) {
  memcpy(devicesGot, d, sizeof(devicesGot));
  devicesSet++;
}
void controllerSetSettings(const lab::AutomationSettings &) {}
void controllerSetWeek(const WeekEntry *e, int n) { weekGot.assign(e, e + n); }
void controllerSetBookings(int32_t, const lab::Session *b, int n) {
  bookingsGot.assign(b, b + n);
  bookingsSet++;
}
bool controllerNextEvent(LabEvent *) { return false; }
void controllerEventSaved(const LabEvent &) {}
bool controllerNextAbsence(AbsenceRecord *) { return false; }
void controllerAbsenceSaved(const AbsenceRecord &) {}
bool controllerTakePhotoRequest() { return false; }
bool cameraTakePhoto(bool, Photo *out) {
  out->base64 = static_cast<char *>(malloc(5));
  strcpy(out->base64, "QUJD");
  out->width = 640;
  out->height = 480;
  out->takenAt = fake::now(nullptr);
  return true;
}

// --- Tests ------------------------------------------------------------------

static int checks = 0, failures = 0, tests = 0;
static const char *current = "";
#define CHECK(condition)                                              \
  do {                                                                \
    checks++;                                                         \
    if (!(condition)) {                                               \
      failures++;                                                     \
      printf("FAIL %s line %d: %s\n", current, __LINE__, #condition); \
    }                                                                 \
  } while (0)
#define RUN(test)    \
  do {               \
    current = #test; \
    tests++;         \
    fresh();         \
    test();          \
  } while (0)

typedef std::set<std::string> Names;

static void answer(int code, const std::string &body) {
  fake::server = [code, body](const Sent &s, std::string *out) {
    *out = body;
    return code;
  };
}

static void fresh() {
  fake::sent.clear();
  asked.clear();
  weekGot.clear();
  bookingsGot.clear();
  devicesSet = bookingsSet = 0;
  idToken = "token";
  tokenAt = millis();
  memset(handled, 0, sizeof(handled));
  memset(&board, 0, sizeof(board));
  board.temperature = 25;
  board.humidity = 60;
  board.lux = 200;
  answer(200, "{}");
}

static JsonDocument lastWrite() {
  JsonDocument doc;
  CHECK(!fake::sent.empty() && !deserializeJson(doc, fake::sent.back().body.c_str(),
                                                     DeserializationOption::NestingLimit(20)));
  return doc;
}

static Names keys(JsonObjectConst o) {
  Names n;
  for (JsonPairConst p : o) n.insert(p.key().c_str());
  return n;
}

static LabEvent someEvent() {
  LabEvent e;
  memset(&e, 0, sizeof(e));
  strcpy(e.id, "evt-1");
  e.stage = Stage::Suspected;
  e.causes = lab::kCauseSmoke;
  e.smokeMv = 1300;
  e.temperature = NAN;
  e.occurredAt = 1795395600;
  return e;
}

static void liveMatchesTheContract() {
  board.temperature = NAN;
  board.safety = lab::SafetyState::Confirmed;
  board.causes = lab::kCauseSmoke | lab::kCauseHeat;
  strcpy(board.eventId, "evt-9");
  CHECK(sendLive(board));
  JsonDocument doc = lastWrite();
  JsonObjectConst w = doc["writes"][0];
  JsonObjectConst f = w["update"]["fields"];
  CHECK(keys(f) == (Names{"schema", "temperatureC", "humidityPercent", "lightLux", "smokeMilliVolts",
                          "pirMotion", "radarPresent", "occupied", "safety", "slots", "demo", "lastCommands",
                          "wifiRssi", "cameraUrl", "occurredAt"}));
  CHECK(f["temperatureC"].as<JsonObjectConst>().size() == 1);
  CHECK(f["temperatureC"]["nullValue"].isNull());
  JsonObjectConst safety = f["safety"]["mapValue"]["fields"];
  CHECK(keys(safety) == (Names{"state", "warmingUp", "fault", "canCheck", "eventId", "causes"}));
  CHECK(std::string(safety["state"]["stringValue"] | "") == "confirmed");
  CHECK(safety["causes"]["arrayValue"]["values"].size() == 2);
  JsonObjectConst slots = f["slots"]["mapValue"]["fields"];
  CHECK(keys(slots) == (Names{"1", "2", "3", "4", "5"}));
  CHECK(keys(slots["4"]["mapValue"]["fields"]) == (Names{"on", "mode", "reason", "kind"}));
  CHECK(std::string(w["updateTransforms"][0]["fieldPath"] | "") == "updatedAt");
  CHECK(std::string(f["occurredAt"]["timestampValue"] | "").compare(0, 10, "2026-11-23") == 0);
}

static void historyIsCreateOnly() {
  CHECK(sendHistory(board));
  JsonDocument doc = lastWrite();
  JsonObjectConst w = doc["writes"][0];
  CHECK(w["currentDocument"]["exists"].as<bool>() == false);
  CHECK(std::string(w["updateTransforms"][0]["fieldPath"] | "") == "receivedAt");
  CHECK(keys(w["update"]["fields"]["outputs"]["mapValue"]["fields"]) ==
        (Names{"1", "2", "3", "4", "5"}));
  CHECK(w["update"]["fields"]["recordedAt"].is<JsonObjectConst>());
}

static void newAlertIsComplete() {
  CHECK(sendEvent(someEvent()));
  JsonDocument doc = lastWrite();
  JsonObjectConst w = doc["writes"][0];
  JsonObjectConst f = w["update"]["fields"];
  CHECK(keys(f) == (Names{"schema", "category", "title", "occurredAt", "smokeMilliVolts",
                          "temperatureC", "stage", "causes"}));
  CHECK(std::string(f["schema"]["integerValue"] | "") == "2");
  CHECK(std::string(f["stage"]["stringValue"] | "") == "suspected");
  CHECK(!w["updateMask"].is<JsonObjectConst>());
  CHECK(std::string(w["updateTransforms"][0]["fieldPath"] | "") == "receivedAt");
}

static void alertUpdateTouchesOnlyWhatTheRulesAllow() {
  const Names allowed = {"stage", "causes", "confirmedAt", "clearedAt", "closedAt", "outcome", "checkedBy"};
  const Stage stages[] = {Stage::Suspected, Stage::Confirmed, Stage::Clear, Stage::Dismissed,
                          Stage::Checked,   Stage::Fault,     Stage::Recovered};
  for (Stage stage : stages) {
    LabEvent e = someEvent();
    e.created = true;
    e.stage = stage;
    e.confirmedAt = e.occurredAt + 30;
    if (stage != Stage::Confirmed) e.clearedAt = e.occurredAt + 90;
    e.closedAt = e.occurredAt + 200;
    if (stage == Stage::Checked) {
      e.outcome = Outcome::Test;
      strcpy(e.checkedBy, "Aina");
    }
    fake::sent.clear();
    CHECK(sendEvent(e));
    JsonDocument doc = lastWrite();
    JsonObjectConst w = doc["writes"][0];
    Names mask;
    for (JsonVariantConst v : w["updateMask"]["fieldPaths"].as<JsonArrayConst>()) {
      mask.insert(v.as<const char *>());
    }
    CHECK(keys(w["update"]["fields"]) == mask);
    CHECK(std::includes(allowed.begin(), allowed.end(), mask.begin(), mask.end()));
    CHECK(w["currentDocument"]["exists"].as<bool>());
    CHECK(!w["updateTransforms"].is<JsonArrayConst>());
  }
}

static void lostAnswerBecomesAnUpdate() {
  fake::server = [](const Sent &s, std::string *out) {
    *out = "{}";
    return s.body.find("updateMask") == std::string::npos ? 403 : 200;
  };
  CHECK(sendEvent(someEvent()));
  CHECK(fake::sent.size() == 2);
}

static void failedAlertIsNotSaved() {
  answer(500, "{}");
  CHECK(!sendEvent(someEvent()));
  answer(-1, "");
  CHECK(!sendEvent(someEvent()));
}

static std::string command(const char *key, const char *id, int age, const std::string &more) {
  return std::string("{\"fields\":{\"") + key + "\":{\"mapValue\":{\"fields\":{\"id\":{\"stringValue\":\"" +
         id + "\"},\"at\":{\"timestampValue\":\"" + timestamp(fake::now(nullptr) - age).c_str() + "\"}" +
         more + "}}}}}";
}

static void commandRunsOnce() {
  answer(200, command("slot2", "a1", 5,
                      ",\"mode\":{\"stringValue\":\"manual\"},\"on\":{\"booleanValue\":true}"));
  CHECK(readCommands());
  CHECK(!readCommands());
  CHECK(asked.size() == 1 && asked[0] == "slot2 manual on");
  CHECK(handled[1].accepted);
}

static void oldCommandIsIgnored() {
  answer(200, command("allAuto", "old", 300, ""));
  readCommands();
  CHECK(asked.empty() && !handled[5].accepted);
}

// After a restart the board finds the last request, long done. Calling it
// refused would put a red error under a light that is fine.
static void oldCommandIsNotReportedAsRefused() {
  answer(200, command("slot1", "done-before", 300,
                      ",\"mode\":{\"stringValue\":\"manual\"},\"on\":{\"booleanValue\":true}"));
  readCommands();
  answer(200, command("slot2", "new", 5,
                      ",\"mode\":{\"stringValue\":\"manual\"},\"on\":{\"booleanValue\":false}"));
  readCommands();
  answer(200, "{}");
  CHECK(sendLive(board));
  JsonDocument doc = lastWrite();
  JsonObjectConst last = doc["writes"][0]["update"]["fields"]["lastCommands"]["mapValue"]["fields"];
  CHECK(keys(last) == (Names{"slot2"}));
  CHECK(last["slot2"]["mapValue"]["fields"]["accepted"]["booleanValue"].as<bool>());
}

static void incompleteCommandIsRefused() {
  answer(200, command("slot1", "b1", 2, ",\"mode\":{\"stringValue\":\"manual\"}"));
  readCommands();
  CHECK(asked.empty() && !handled[0].accepted);
}

static void roomCheckIsPassedOn() {
  answer(200, command("roomCheck", "c1", 1,
                      ",\"eventId\":{\"stringValue\":\"evt-9\"},\"outcome\":{\"stringValue\":\"test\"},"
                      "\"byName\":{\"stringValue\":\"Aina\"}"));
  readCommands();
  CHECK(asked.size() == 1 && asked[0] == "check evt-9 test Aina");
}

static void damagedAnswersChangeNothing() {
  answer(200, "{\"fields\":{\"slot1\":");
  CHECK(!readCommands());
  readDevices();
  readBookings(20780);
  readWeek();
  CHECK(asked.empty() && devicesSet == 0 && bookingsSet == 0 && weekGot.empty());
}

static void halfHoursBecomeBookings() {
  const auto row = [](int slot, const char *id) {
    return "{\"document\":{\"fields\":{\"slot\":{\"integerValue\":\"" + std::to_string(slot) +
           "\"},\"bookingId\":{\"stringValue\":\"" + id + "\"},\"purpose\":{\"stringValue\":\"Study\"}}}}";
  };
  answer(200, "[" + row(21, "a") + "," + row(20, "a") + "," + row(22, "b") + "]");
  readBookings(20780);
  CHECK(bookingsGot.size() == 2);
  if (bookingsGot.size() == 2) {
    CHECK(bookingsGot[0].start == 600 && bookingsGot[0].end == 660);
    CHECK(bookingsGot[1].start == 660 && bookingsGot[1].end == 690);
    CHECK(bookingsGot[0].booking && bookingsGot[1].booking);
  }
}

static void aDayOfHalfHourBookingsFits() {
  std::string rows = "[";
  for (int slot = 14; slot < 42; slot++) {  // 7 am to 9 pm
    if (slot > 14) rows += ",";
    rows += "{\"document\":{\"fields\":{\"slot\":{\"integerValue\":\"" + std::to_string(slot) +
            "\"},\"bookingId\":{\"stringValue\":\"b" + std::to_string(slot) +
            "\"},\"purpose\":{\"stringValue\":\"Study\"},\"approvedBy\":{\"stringValue\":\"Admin\"}}}}";
  }
  answer(200, rows + "]");
  readBookings(20780);
  CHECK(bookingsGot.size() == 28);
  if (bookingsGot.size() == 28) CHECK(bookingsGot[27].end == 21 * 60);
}

// The ids and results firestore.rules looks up before a booking can be taken.
static void attendanceSaysLateOrAbsent() {
  AbsenceRecord a;
  memset(&a, 0, sizeof(a));
  strcpy(a.session.id, "b1795395600000000");
  a.session.start = 600;
  a.session.end = 720;
  struct Case {
    bool booking, arrived;
    const char *result, *suffix;
  };
  const Case cases[] = {{false, false, "noShow", ""},
                        {true, false, "notArrived", ""},
                        {true, true, "arrived", "_arrived"}};
  for (const Case &c : cases) {
    a.session.booking = c.booking;
    a.arrived = c.arrived;
    fake::sent.clear();
    CHECK(sendAbsence(a));
    JsonDocument doc = lastWrite();
    JsonObjectConst update = doc["writes"][0]["update"];
    const std::string name = update["name"] | "";
    const std::string want = std::string("/attendance/2026-11-23_b1795395600000000") + c.suffix;
    CHECK(name.size() > want.size() && name.compare(name.size() - want.size(), want.size(), want) == 0);
    CHECK(std::string(update["fields"]["result"]["stringValue"] | "") == c.result);
    CHECK(std::string(update["fields"]["start"]["integerValue"] | "") == "600");
  }
}

static void timetableUnderstandsBothClocks() {
  answer(200,
         "{\"fields\":{\"entries\":{\"arrayValue\":{\"values\":[{\"mapValue\":{\"fields\":{"
         "\"day\":{\"integerValue\":\"2\"},\"id\":{\"stringValue\":\"x\"},"
         "\"subject\":{\"stringValue\":\"DCS1101\"},\"start\":{\"stringValue\":\"2:00 PM\"},"
         "\"end\":{\"stringValue\":\"16:00\"}}}}]}}}}");
  readWeek();
  CHECK(weekGot.size() == 1);
  if (weekGot.size() == 1) {
    CHECK(weekGot[0].day == 2 && weekGot[0].session.start == 840 && weekGot[0].session.end == 960);
    CHECK(!weekGot[0].session.booking);
  }
}

static void devicesFollowTheRegistry() {
  answer(200,
         "{\"documents\":[{\"fields\":{\"slot\":{\"integerValue\":\"4\"},\"kind\":{\"stringValue\":"
         "\"cooling\"},\"name\":{\"stringValue\":\"Fan\"}}}]}");
  readDevices();
  CHECK(devicesSet == 1 && devicesGot[3].kind == lab::Kind::Cooling);
  CHECK(devicesGot[0].kind == lab::Kind::None);
}

static void timesRoundTrip() {
  const time_t samples[] = {1795395600, 1772323199, 1772323200, 1830297599, 1709164800};
  for (time_t t : samples) CHECK(parseTimestamp(timestamp(t).c_str()) == t);
}

static void demoCommandIsPassedOn() {
  answer(200, command("demo", "d1", 1,
                      ",\"on\":{\"booleanValue\":true},\"minute\":{\"integerValue\":\"465\"}"));
  readCommands();
  CHECK(asked.size() == 1 && asked[0] == "demo on 465");
}

static void problemMatchesTheRules() {
  CHECK(sendProblem(3));
  JsonDocument doc = lastWrite();
  JsonObjectConst w = doc["writes"][0];
  CHECK(keys(w["update"]["fields"]) == (Names{"source", "location", "note", "status"}));
  CHECK(strlen(w["update"]["fields"]["note"]["stringValue"] | "") <= 300);
  CHECK(std::string(w["updateTransforms"][0]["fieldPath"] | "") == "createdAt");
}

// Back in order: the board closes the record it opened, and changes nothing
// else in it.
static void recoveryClosesTheRecord() {
  CHECK(sendProblem(1));
  CHECK(sendRecovery(1));
  JsonDocument doc = lastWrite();
  JsonObjectConst w = doc["writes"][0];
  CHECK(std::string(w["update"]["name"] | "").find("/health/sys-lux-") != std::string::npos);
  CHECK(keys(w["update"]["fields"]) == (Names{"status", "fixedBy"}));
  CHECK(std::string(w["update"]["fields"]["status"]["stringValue"] | "") == "fixed");
  CHECK(w["updateMask"]["fieldPaths"].size() == 2);
  CHECK(std::string(w["updateTransforms"][0]["fieldPath"] | "") == "fixedAt");
  CHECK(w["currentDocument"]["exists"].as<bool>());
  // Unknown record (from before a restart): nothing is sent.
  const size_t before = fake::sent.size();
  CHECK(sendRecovery(1));
  CHECK(fake::sent.size() == before);
}

// In demo mode a problem is its own record, marked, so it can be shown again.
static void demoProblemIsMarked() {
  board.demo = true;
  CHECK(sendProblem(0));
  board.demo = false;
  JsonDocument doc = lastWrite();
  JsonObjectConst w = doc["writes"][0];
  CHECK(std::string(w["update"]["name"] | "").find("/health/demo-sys-dht-") != std::string::npos);
  CHECK(keys(w["update"]["fields"]) == (Names{"source", "location", "note", "status", "demo"}));
  CHECK(std::string(w["update"]["fields"]["note"]["stringValue"] | "").rfind("Demo: ", 0) == 0);
}

static void photoIsValidJson() {
  CHECK(sendPhoto(true));
  JsonDocument doc = lastWrite();
  CHECK(keys(doc["fields"].as<JsonObjectConst>()) == (Names{"jpeg", "width", "height", "capturedAt"}));
}

int main() {
  RUN(liveMatchesTheContract);
  RUN(historyIsCreateOnly);
  RUN(newAlertIsComplete);
  RUN(alertUpdateTouchesOnlyWhatTheRulesAllow);
  RUN(lostAnswerBecomesAnUpdate);
  RUN(failedAlertIsNotSaved);
  RUN(commandRunsOnce);
  RUN(oldCommandIsIgnored);
  RUN(oldCommandIsNotReportedAsRefused);
  RUN(incompleteCommandIsRefused);
  RUN(roomCheckIsPassedOn);
  RUN(damagedAnswersChangeNothing);
  RUN(halfHoursBecomeBookings);
  RUN(aDayOfHalfHourBookingsFits);
  RUN(attendanceSaysLateOrAbsent);
  RUN(timetableUnderstandsBothClocks);
  RUN(devicesFollowTheRegistry);
  RUN(timesRoundTrip);
  RUN(demoCommandIsPassedOn);
  RUN(problemMatchesTheRules);
  RUN(demoProblemIsMarked);
  RUN(recoveryClosesTheRecord);
  RUN(photoIsValidJson);
  printf("%d cloud tests, %d checks, %d failures\n", tests, checks, failures);
  return failures == 0 ? 0 : 1;
}
