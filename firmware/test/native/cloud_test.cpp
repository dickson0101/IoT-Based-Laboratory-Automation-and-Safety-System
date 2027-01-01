// What the board sends to Firestore, and what it makes of the answers.
// The field lists are the ones in the app repository's firestore.rules and
// docs/data-contract.md. Nothing here reaches the network.
#include "fake_cloud.h"

#include "../../src/cloud.cpp"

#include <algorithm>
#include <map>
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
static Peak peak = {NAN, -1};
Peak controllerTakePeak() {
  const Peak taken = peak;
  peak = {NAN, -1};
  return taken;
}
static std::vector<Second> kept;
int controllerSecondsAfter(uint32_t after, Second out[SECONDS_KEPT]) {
  int count = 0;
  for (const Second &s : kept) {
    if (s.at > after) out[count++] = s;
  }
  return count;
}
bool requestSlot(int slot, bool manual, bool on, uint32_t holdSeconds) {
  char line[48];
  snprintf(line, sizeof(line), "slot%d %s %s%s", slot + 1, manual ? "manual" : "auto", on ? "on" : "off",
           holdSeconds ? (" hold" + std::to_string(holdSeconds / 60)).c_str() : "");
  asked.push_back(line);
  return true;
}
void requestAllAutomatic() { asked.push_back("allAuto"); }
static const char *howName(CheckedHow how) {
  return how == CheckedHow::Camera ? "camera" : how == CheckedHow::Person ? "person" : "none";
}
bool requestRoomCheck(const char *id, Outcome o, const char *by, CheckedHow how) {
  asked.push_back(std::string("check ") + id + " " + (o == Outcome::Test ? "test" : "other") + " " +
                  by + " " + howName(how));
  return how != CheckedHow::None;
}
bool requestRaiseHigh(const char *id, const char *by, CheckedHow how) {
  asked.push_back(std::string("high ") + id + " " + by + " " + howName(how));
  return how != CheckedHow::None;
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
static std::vector<std::string> cancelledGot;
static int cancelledSet = 0;
void controllerSetCancelled(int32_t, const char ids[][32], int n) {
  cancelledGot.assign(ids, ids + n);
  cancelledSet++;
}
void controllerSetBookings(int32_t, const lab::Session *b, int n) {
  bookingsGot.assign(b, b + n);
  bookingsSet++;
}
bool controllerNextEvent(LabEvent *) { return false; }
void controllerEventSaved(const LabEvent &) {}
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

// A semester from [from] to [to] whose weekly classes are [week] (written
// as a document with "entries"), the way runQuery answers.
static std::string semesterRow(const std::string &week, const char *from = "2026-09-01",
                               const char *to = "2026-12-20") {
  JsonDocument d;
  deserializeJson(d, week.c_str(), DeserializationOption::NestingLimit(20));
  JsonDocument rows;
  JsonObject f = rows[0]["document"]["fields"].to<JsonObject>();
  f["from"]["stringValue"] = from;
  f["to"]["stringValue"] = to;
  f["entries"] = d["fields"]["entries"];
  std::string out;
  serializeJson(rows, out);
  return out;
}

static void fresh() {
  fake::sent.clear();
  asked.clear();
  weekGot.clear();
  bookingsGot.clear();
  devicesSet = bookingsSet = 0;
  idToken = "token";
  tokenAt = millis();
  cancelledGot.clear();
  cancelledSet = 0;
  memset(outbox, 0, sizeof(outbox));
  memset(queued, 0, sizeof(queued));
  queuedNext = 0;
  recipients = {};
  newProblem = -1;
  resetStats(dayWaiting, -1);
  dayCarried.day = -1;
  memset(handled, 0, sizeof(handled));
  memset(&board, 0, sizeof(board));
  board.temperature = 25;
  board.humidity = 60;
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
  // No light sensor or PIR since 2026-12-04.
  CHECK(keys(f) == (Names{"schema", "temperatureC", "humidityPercent", "smokeMilliVolts",
                          "radarPresent", "occupied", "safety", "slots", "demo", "lastCommands",
                          "wifiRssi", "cameraUrl", "occurredAt"}));
  CHECK(f["temperatureC"].as<JsonObjectConst>().size() == 1);
  CHECK(f["temperatureC"]["nullValue"].isNull());
  JsonObjectConst safety = f["safety"]["mapValue"]["fields"];
  CHECK(keys(safety) ==
        (Names{"state", "level", "warmingUp", "fault", "canCheck", "canRaise", "eventId",
               "causes"}));
  CHECK(std::string(safety["state"]["stringValue"] | "") == "confirmed");
  CHECK(safety["causes"]["arrayValue"]["values"].size() == 2);
  JsonObjectConst slots = f["slots"]["mapValue"]["fields"];
  CHECK(keys(slots) == (Names{"1", "2", "3", "4", "5"}));
  CHECK(keys(slots["4"]["mapValue"]["fields"]) == (Names{"on", "mode", "reason", "kind"}));
  CHECK(std::string(w["updateTransforms"][0]["fieldPath"] | "") == "updatedAt");
  CHECK(std::string(f["occurredAt"]["timestampValue"] | "").compare(0, 10, "2026-11-23") == 0);
}

static void liveSaysTheLevel() {
  board.safety = lab::SafetyState::Confirmed;
  board.level = lab::GasLevel::High;
  CHECK(sendLive(board));
  JsonDocument doc = lastWrite();
  JsonObjectConst safety = doc["writes"][0]["update"]["fields"]["safety"]["mapValue"]["fields"];
  CHECK(std::string(safety["level"]["stringValue"] | "") == "high");
}

static void closedWhileHighSaysWho() {
  board.safety = lab::SafetyState::Paused;
  board.causes = lab::kCauseSmoke;
  board.level = lab::GasLevel::None;
  strcpy(board.pausedBy, "Aina");
  CHECK(sendLive(board));
  JsonDocument doc = lastWrite();
  JsonObjectConst safety = doc["writes"][0]["update"]["fields"]["safety"]["mapValue"]["fields"];
  CHECK(std::string(safety["state"]["stringValue"] | "") == "paused");
  CHECK(std::string(safety["level"]["stringValue"] | "") == "none");
  CHECK(std::string(safety["pausedBy"]["stringValue"] | "") == "Aina");
  CHECK(safety["pausedUntil"].isNull());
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

static void aRecordCarriesEverySecond() {
  secondsSentTo = 0;
  // The third second is missing, and the gas sensor was warming up at first.
  kept = {{1000, 221, 60, NO_READING, false}, {1001, 354, 60, 1310, true}, {1003, 230, 61, 700, true}};
  CHECK(sendHistory(board));
  JsonDocument doc = lastWrite();
  JsonObjectConst f = doc["writes"][0]["update"]["fields"];
  auto text = [&](const char *name) { return std::string(f[name]["stringValue"] | ""); };
  CHECK(std::string(f["secondsFrom"]["integerValue"] | "") == "1000");
  CHECK(text("temperatureSeconds") == "22.1,35.4,,23.0");
  CHECK(text("humiditySeconds") == "60,60,,61");
  CHECK(text("smokeSeconds") == ",1310,,700");
  CHECK(text("presentSeconds") == "01-1");
  CHECK(fabs(f["temperatureMaxC"]["doubleValue"].as<float>() - 35.4f) < 0.01f);
  CHECK(std::string(f["smokeMaxMilliVolts"]["integerValue"] | "") == "1310");
  // Sent once: the next record starts after them.
  kept.push_back({1004, 231, 61, 690, false});
  CHECK(sendHistory(board));
  JsonDocument next = lastWrite();
  JsonObjectConst n = next["writes"][0]["update"]["fields"];
  CHECK(std::string(n["secondsFrom"]["integerValue"] | "") == "1004");
  CHECK(std::string(n["temperatureSeconds"]["stringValue"] | "") == "23.1");
  // A failed write keeps them for the next one.
  kept.push_back({1005, 232, 61, 690, false});
  answer(500, "{}");
  CHECK(!sendHistory(board));
  answer(200, "{}");
  CHECK(sendHistory(board));
  JsonDocument last = lastWrite();
  CHECK(std::string(last["writes"][0]["update"]["fields"]["secondsFrom"]["integerValue"] | "") ==
        "1005");
  kept.clear();
}

static void theDayKeepsAPeakBetweenTwoSamples() {
  resetStats(dayWaiting, dayWaiting.day);
  peak = {35.4f, 1310};
  sampleDay(board);
  CHECK(fabs(dayWaiting.tempMax - 35.4f) < 0.01f && dayWaiting.smokeMax == 1310);
  sampleDay(board);
  CHECK(fabs(dayWaiting.tempMax - 35.4f) < 0.01f);
  resetStats(dayWaiting, dayWaiting.day);
}

static void newAlertIsComplete() {
  CHECK(sendEvent(someEvent()));
  JsonDocument doc = lastWrite();
  JsonObjectConst w = doc["writes"][0];
  JsonObjectConst f = w["update"]["fields"];
  CHECK(keys(f) == (Names{"schema", "category", "title", "occurredAt", "smokeMilliVolts",
                          "temperatureC", "stage", "causes", "level"}));
  CHECK(std::string(f["level"]["stringValue"] | "") == "low");
  CHECK(std::string(f["schema"]["integerValue"] | "") == "2");
  CHECK(std::string(f["stage"]["stringValue"] | "") == "suspected");
  CHECK(!w["updateMask"].is<JsonObjectConst>());
  CHECK(std::string(w["updateTransforms"][0]["fieldPath"] | "") == "receivedAt");
}

static void alertUpdateTouchesOnlyWhatTheRulesAllow() {
  const Names allowed = {"stage",   "causes",    "confirmedAt", "clearedAt",  "closedAt",
                         "outcome", "checkedBy", "checkedHow",  "level",      "raisedBy"};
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
      e.outcome = Outcome::False;
      strcpy(e.checkedBy, "Aina");
      e.how = CheckedHow::Camera;
      e.high = true;
      strcpy(e.raisedBy, "Aina");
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

static void keepOnCarriesItsMinutes() {
  answer(200, command("slot1", "k1", 5,
                      ",\"mode\":{\"stringValue\":\"manual\"},\"on\":{\"booleanValue\":true},"
                      "\"holdMinutes\":{\"integerValue\":\"120\"}"));
  CHECK(readCommands());
  CHECK(asked.size() == 1 && asked[0] == "slot1 manual on hold120");
  // Never longer than 12 hours.
  answer(200, command("slot1", "k2", 5,
                      ",\"mode\":{\"stringValue\":\"manual\"},\"on\":{\"booleanValue\":true},"
                      "\"holdMinutes\":{\"integerValue\":\"5000\"}"));
  CHECK(readCommands());
  CHECK(asked.size() == 2 && asked[1] == "slot1 manual on hold720");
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
                      "\"how\":{\"stringValue\":\"camera\"},\"byName\":{\"stringValue\":\"Aina\"}"));
  readCommands();
  CHECK(asked.size() == 1 && asked[0] == "check evt-9 test Aina camera");
  CHECK(handled[6].accepted);
}

static void raiseHighIsPassedOn() {
  answer(200, command("raiseHigh", "h1", 1,
                      ",\"eventId\":{\"stringValue\":\"evt-9\"},"
                      "\"how\":{\"stringValue\":\"person\"},\"byName\":{\"stringValue\":\"Aina\"}"));
  readCommands();
  CHECK(asked.size() == 1 && asked[0] == "high evt-9 Aina person");
  CHECK(handled[8].accepted);
}

static void raiseHighWithoutHowIsRefused() {
  answer(200, command("raiseHigh", "h2", 1,
                      ",\"eventId\":{\"stringValue\":\"evt-9\"},\"byName\":{\"stringValue\":\"Aina\"}"));
  readCommands();
  CHECK(asked.size() == 1 && !handled[8].accepted);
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

static void timetableUnderstandsBothClocks() {
  answer(200, semesterRow(
         "{\"fields\":{\"entries\":{\"arrayValue\":{\"values\":[{\"mapValue\":{\"fields\":{"
         "\"day\":{\"integerValue\":\"2\"},\"id\":{\"stringValue\":\"x\"},"
         "\"subject\":{\"stringValue\":\"DCS1101\"},\"start\":{\"stringValue\":\"2:00 PM\"},"
         "\"end\":{\"stringValue\":\"16:00\"}}}}]}}}}"));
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
  CHECK(std::string(w["update"]["name"] | "").find("/health/sys-mq2-fault-") != std::string::npos);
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

// Marked fixed (403) or deleted (404) by a person first: not tried again.
static void recoveryOfAClosedRecordIsNotRepeated() {
  for (const int code : {403, 404}) {
    problemRecord[0] = "sys-dht-2026-12-22";
    answer(code, "{}");
    CHECK(sendRecovery(0));
    CHECK(problemRecord[0].isEmpty());
  }
  // No answer or a server fault: kept for another try.
  for (const int code : {-1, 500, 429}) {
    problemRecord[0] = "sys-dht-2026-12-22";
    answer(code, "{}");
    CHECK(!sendRecovery(0));
    CHECK(!problemRecord[0].isEmpty());
  }
  problemRecord[0] = "";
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

static JsonDocument photoDoc(const char *name) {
  JsonDocument doc;
  for (const Sent &s : fake::sent) {
    if (s.url.find(std::string("/camera/") + name + "?") != std::string::npos) {
      CHECK(!deserializeJson(doc, s.body.c_str()));
    }
  }
  return doc;
}

static void photoIsValidJson() {
  strcpy(board.eventId, "evt-7");
  CHECK(sendPhoto(true));
  CHECK(keys(photoDoc("latest")["fields"].as<JsonObjectConst>()) ==
        (Names{"jpeg", "width", "height", "capturedAt"}));
  // An alarm's photo is also kept on its own, with its alarm.
  JsonDocument alarm = photoDoc("alarm");
  CHECK(keys(alarm["fields"].as<JsonObjectConst>()) ==
        (Names{"jpeg", "width", "height", "capturedAt", "eventId"}));
  CHECK(std::string(alarm["fields"]["eventId"]["stringValue"] | "") == "evt-7");
  // Every alarm's photo is also kept for good, under its own event.
  bool kept = false;
  for (const Sent &x : fake::sent) {
    if (x.url.find("/alarmPhotos/evt-7?") != std::string::npos) kept = true;
  }
  CHECK(kept);
  // An ordinary photo does not replace it.
  fake::sent.clear();
  CHECK(sendPhoto(false));
  CHECK(photoDoc("alarm").isNull());
}

// --- Alarm messages -----------------------------------------------------------

static void twoOfEach() {
  recipients.emailOn = recipients.whatsappOn = true;
  recipients.emailCount = 2;
  strcpy(recipients.emails[0], "a@example.test");
  strcpy(recipients.emails[1], "b@example.test");
  recipients.phoneCount = 2;
  strcpy(recipients.phones[0], "60123456789");
  strcpy(recipients.phones[1], "60198765432");
}

// Email and WhatsApp accept everything; Firestore saves everything.
static void servicesAccept(int emailCode = 200, int whatsappCode = 200) {
  fake::server = [emailCode, whatsappCode](const Sent &s, std::string *out) {
    if (s.url.find("emailjs.com") != std::string::npos) {
      *out = "OK";
      return emailCode;
    }
    if (s.url.find("ultramsg.com") != std::string::npos) {
      *out = whatsappCode == 200 ? "{\"sent\":\"true\",\"message\":\"ok\"}" : "{\"error\":\"x\"}";
      return whatsappCode;
    }
    *out = "{}";
    return 200;
  };
}

static int sentTo(const char *host) {
  int n = 0;
  for (const Sent &s : fake::sent) n += s.url.find(host) != std::string::npos;
  return n;
}

static LabEvent confirmedSmoke() {
  LabEvent e = someEvent();
  e.category = Category::Safety;
  e.confirmedAt = e.occurredAt;
  e.smokeMv = 2300;
  e.high = true;
  return e;
}

static void instanceIsTakenFromAPastedAddress() {
  char id[24];
  CHECK(ultraMsgInstance(id));
  CHECK(std::string(id) == "instance123456");
}

static void highAlarmGoesOutOnceOnBothChannels() {
  twoOfEach();
  servicesAccept();
  const LabEvent e = confirmedSmoke();
  board.smokeMv = 2450;  // the message gives the reading now, not at the start
  queueAlarm(e);
  queueAlarm(e);  // the same alarm again: nothing more
  for (int i = 0; i < 6; i++) serviceOutbox();
  CHECK(sentTo("emailjs.com") == 1);      // one email, to both addresses
  CHECK(sentTo("ultramsg.com") == 2);     // one WhatsApp per phone
  JsonDocument email;
  for (const Sent &s : fake::sent) {
    if (s.url.find("emailjs.com") != std::string::npos) deserializeJson(email, s.body.c_str());
  }
  CHECK(std::string(email["template_params"]["to_email"] | "") == "a@example.test,b@example.test");
  CHECK(std::string(email["template_params"]["subject"] | "").find("High gas alarm") == 0);
  CHECK(std::string(email["template_params"]["message"] | "").find("2450 mV") != std::string::npos);
  CHECK(std::string(email["accessToken"] | "") == "private-test");
  bool whatsappToInstance = false, formBody = false;
  for (const Sent &s : fake::sent) {
    if (s.url == "https://api.ultramsg.com/instance123456/messages/chat") whatsappToInstance = true;
    if (s.body.find("token=token-test&to=60123456789&body=High%20gas%20alarm") == 0) formBody = true;
  }
  CHECK(whatsappToInstance);
  CHECK(formBody);
  // The result goes on the alarm, only what the services answered.
  JsonDocument doc = lastWrite();
  JsonObjectConst w = doc["writes"][0];
  CHECK(std::string(w["update"]["name"] | "").find("/alerts/") != std::string::npos);
  CHECK(w["updateMask"]["fieldPaths"].size() == 1);
  JsonObjectConst n = w["update"]["fields"]["notify"]["mapValue"]["fields"];
  CHECK(std::string(n["email"]["stringValue"] | "") == "accepted");
  CHECK(std::string(n["whatsapp"]["stringValue"] | "") == "accepted");
  for (int i = 0; i < OUTBOX; i++) CHECK(!outbox[i].used);
}

static void failedChannelIsTriedThreeTimesThenMarkedFailed() {
  twoOfEach();
  servicesAccept(200, 500);
  queueAlarm(confirmedSmoke());
  for (int round = 0; round < 6; round++) {
    for (int i = 0; i < 3; i++) serviceOutbox();
    fake::ms += NOTIFY_RETRY_MS;
  }
  CHECK(sentTo("emailjs.com") == 1);
  CHECK(sentTo("ultramsg.com") == 2 * NOTIFY_TRIES);
  JsonDocument doc = lastWrite();
  JsonObjectConst n = doc["writes"][0]["update"]["fields"]["notify"]["mapValue"]["fields"];
  CHECK(std::string(n["email"]["stringValue"] | "") == "accepted");
  CHECK(std::string(n["whatsapp"]["stringValue"] | "") == "failed");
  // Why, in the service's own words, so a person can fix it.
  CHECK(std::string(n["whatsappWhy"]["stringValue"] | "") == "500 x");
  CHECK(n["emailWhy"].isNull());
}

static void onlyHighRecentAlarmsAreSent() {
  twoOfEach();
  servicesAccept();
  LabEvent suspected = someEvent();
  suspected.confirmedAt = 0;
  queueAlarm(suspected);
  LabEvent old = confirmedSmoke();
  strcpy(old.id, "old");
  old.occurredAt = static_cast<uint32_t>(fake::now(nullptr)) - NOTIFY_MAX_AGE_S - 60;
  queueAlarm(old);
  // Medium is for the technicians' phones only: no email, no WhatsApp.
  LabEvent medium = confirmedSmoke();
  strcpy(medium.id, "medium");
  medium.high = false;
  queueAlarm(medium);
  for (int i = 0; i < 4; i++) serviceOutbox();
  CHECK(sentTo("emailjs.com") == 0);
  CHECK(sentTo("ultramsg.com") == 0);
}

static void switchedOffOrNobodyMeansNothingSent() {
  twoOfEach();
  recipients.whatsappOn = false;
  recipients.emailCount = 0;
  servicesAccept();
  queueAlarm(confirmedSmoke());
  for (int i = 0; i < 4; i++) serviceOutbox();
  CHECK(sentTo("emailjs.com") == 0);
  CHECK(sentTo("ultramsg.com") == 0);
}

static void newSensorProblemSendsOneEmail() {
  twoOfEach();
  servicesAccept();
  CHECK(sendProblem(0));
  CHECK(newProblem == 0);
  queueProblem(problemRecord[0].c_str(), newProblem, false);
  queueProblem(problemRecord[0].c_str(), newProblem, false);
  for (int i = 0; i < 4; i++) serviceOutbox();
  CHECK(sentTo("emailjs.com") == 1);
  CHECK(sentTo("ultramsg.com") == 0);  // email only
}

static void keysAreSharedForTheOfflineMessage() {
  fake::sent.clear();
  answer(200, "{}");
  CHECK(shareSenders());
  CHECK(fake::sent.size() == 1);
  const std::string body(fake::sent.back().body.c_str());
  CHECK(body.find("/private/senders") != std::string::npos);
  CHECK(body.find("private-test") != std::string::npos);
  CHECK(body.find("REQUEST_TIME") != std::string::npos);
  answer(403, "{}");
  CHECK(!shareSenders());
}

static void recipientsAreReadAndChecked() {
  answer(200,
         "{\"fields\":{\"emailOn\":{\"booleanValue\":true},\"whatsappOn\":{\"booleanValue\":false},"
         "\"emails\":{\"arrayValue\":{\"values\":[{\"stringValue\":\"x@example.test\"},"
         "{\"stringValue\":\"not an email\"}]}},"
         "\"phones\":{\"arrayValue\":{\"values\":[{\"stringValue\":\"60123456789\"}]}}}}");
  readRecipients();
  CHECK(recipients.emailOn);
  CHECK(!recipients.whatsappOn);
  CHECK(recipients.emailCount == 1);
  CHECK(std::string(recipients.emails[0]) == "x@example.test");
  CHECK(recipients.phoneCount == 1);
  answer(404, "{}");
  readRecipients();
  CHECK(recipients.emailCount == 0 && !recipients.emailOn);
}

// A class cancelled for the day is passed on; none saved means none.
static void cancelledClassesAreRead() {
  answer(200,
         "{\"fields\":{\"ids\":{\"arrayValue\":{\"values\":[{\"stringValue\":\"sch-1\"},"
         "{\"stringValue\":\"sch-9\"}]}}}}");
  readCancelled(20000);
  CHECK(cancelledSet == 1);
  CHECK(cancelledGot == (std::vector<std::string>{"sch-1", "sch-9"}));
  CHECK(fake::sent.back().url.find("/timetable/cancel-2026-11-23") != std::string::npos);
  answer(404, "{}");
  readCancelled(20000);
  CHECK(cancelledGot.empty());
  answer(500, "{}");
  readCancelled(20000);
  CHECK(cancelledSet == 2);  // a failed read changes nothing
}

static void courseCodeNamesTheClass() {
  answer(200, semesterRow(
         "{\"fields\":{\"entries\":{\"arrayValue\":{\"values\":["
         "{\"mapValue\":{\"fields\":{\"day\":{\"integerValue\":\"0\"},\"id\":{\"stringValue\":\"a\"},"
         "\"start\":{\"stringValue\":\"9:00 AM\"},\"end\":{\"stringValue\":\"11:00 AM\"},"
         "\"subject\":{\"stringValue\":\"Embedded Systems\"},\"code\":{\"stringValue\":\"EEE3013\"}}}},"
         "{\"mapValue\":{\"fields\":{\"day\":{\"integerValue\":\"1\"},\"id\":{\"stringValue\":\"b\"},"
         "\"start\":{\"stringValue\":\"9:00 AM\"},\"end\":{\"stringValue\":\"11:00 AM\"},"
         "\"subject\":{\"stringValue\":\"Networks\"}}}}]}}}}"));
  readWeek();
  CHECK(weekGot.size() == 2);
  if (weekGot.size() == 2) {
    CHECK(std::string(weekGot[0].session.title) == "EEE3013");
    CHECK(std::string(weekGot[1].session.title) == "Networks");
  }
}

// The day's numbers go as increments, so nothing is counted twice.
static void dayNumbersGoAsIncrements() {
  board.temperature = 26;
  board.humidity = 60;
  board.smokeMv = 550;
  board.occupied = true;
  board.kind[0] = lab::Kind::Light;
  board.on[0] = true;
  sampleDay(board);
  board.temperature = 30;
  board.occupied = false;
  board.on[0] = false;
  sampleDay(board);
  answer(200, "{}");
  flushDays();
  JsonDocument doc = lastWrite();
  JsonObjectConst w = doc["writes"][0];
  CHECK(std::string(w["update"]["name"] | "").find("/dailyStats/2026-11-23") != std::string::npos);
  CHECK(w["updateMask"]["fieldPaths"].size() == 1);
  std::map<std::string, std::string> got;
  for (JsonObjectConst x : w["updateTransforms"].as<JsonArrayConst>()) {
    std::string kind = "time", value;
    if (!x["increment"].isNull()) {
      kind = "+";
      value = x["increment"]["integerValue"].isNull()
                  ? std::to_string(x["increment"]["doubleValue"].as<int>())
                  : std::string(x["increment"]["integerValue"] | "");
    } else if (!x["maximum"].isNull()) {
      kind = "max";
      value = std::to_string(x["maximum"]["doubleValue"].as<int>());
    } else if (!x["minimum"].isNull()) {
      kind = "min";
      value = std::to_string(x["minimum"]["doubleValue"].as<int>());
    }
    got[std::string(x["fieldPath"] | "")] = kind + value;
  }
  CHECK(got["minutes"] == "+2");
  CHECK(got["occupiedMinutes"] == "+1");
  CHECK(got["lightMinutes"] == "+1");
  CHECK(got["tempSum"] == "+56");
  CHECK(got["tempMax"] == "max30");
  CHECK(got["tempMin"] == "min26");
  CHECK(got["smokeMax"] == "max550");
  CHECK(got.count("coolingMinutes") == 0);  // nothing to add
  // Sent: the next send starts from zero.
  const size_t before = fake::sent.size();
  flushDays();
  CHECK(fake::sent.size() == before);
}

static void aFailedSendKeepsTheNumbers() {
  sampleDay(board);
  answer(500, "{}");
  flushDays();
  CHECK(dayWaiting.minutes == 1);
  answer(200, "{}");
  flushDays();
  CHECK(dayWaiting.minutes == 0);
}

// The classes of the semester that covers today; none between semesters.
static void theSemesterThatCoversTodayCounts() {
  const std::string week =
      "{\"fields\":{\"entries\":{\"arrayValue\":{\"values\":["
      "{\"mapValue\":{\"fields\":{\"day\":{\"integerValue\":\"0\"},\"id\":{\"stringValue\":\"a\"},"
      "\"start\":{\"stringValue\":\"9:00 AM\"},\"end\":{\"stringValue\":\"11:00 AM\"},"
      "\"subject\":{\"stringValue\":\"Embedded Systems\"}}}}]}}}}";
  answer(200, semesterRow(week, "2026-12-01", "2027-03-31"));  // the fake day is 2026-11-23
  readWeek();
  CHECK(weekGot.empty());
  const std::string query = fake::sent.back().body;
  CHECK(fake::sent.back().url.find(":runQuery") != std::string::npos);
  CHECK(query.find("\"semesters\"") != std::string::npos);
  CHECK(query.find("GREATER_THAN_OR_EQUAL") != std::string::npos);
  CHECK(query.find("2026-11-23") != std::string::npos);
  answer(200, semesterRow(week, "2026-09-01", "2026-12-20"));
  readWeek();
  CHECK(weekGot.size() == 1);
  answer(200, "[{\"readTime\":\"2026-11-23T01:00:00Z\"}]");  // no semester left
  readWeek();
  CHECK(weekGot.empty());
  answer(200, semesterRow(week));
  readWeek();
  answer(500, "{}");
  readWeek();
  CHECK(weekGot.size() == 1);  // a failed read keeps what the board had
}

// --- One person's message (booking cancelled) -------------------------------

static std::string outboxRow(const char *email, const char *phone) {
  return std::string("[{\"document\":{\"name\":\"projects/p/databases/(default)/documents/labs/"
                     "lab-b03/outbox/c-b1-660\",\"fields\":{") +
         "\"toEmail\":{\"stringValue\":\"" + email + "\"},\"toPhone\":{\"stringValue\":\"" +
         phone +
         "\"},\"subject\":{\"stringValue\":\"Booking cancelled: B03\"},"
         "\"text\":{\"stringValue\":\"Your booking was cancelled. Reason: Repairs.\"},"
         "\"status\":{\"stringValue\":\"waiting\"}}}}]";
}

static void outboxAnswers(const std::string &rows) {
  fake::server = [rows](const Sent &s, std::string *out) {
    if (s.url.find(":runQuery") != std::string::npos) {
      *out = rows;
      return 200;
    }
    if (s.url.find("emailjs.com") != std::string::npos) {
      *out = "OK";
      return 200;
    }
    if (s.url.find("ultramsg.com") != std::string::npos) {
      *out = "{\"sent\":\"true\",\"message\":\"ok\"}";
      return 200;
    }
    *out = "{}";
    return 200;
  };
}

static JsonDocument lastOutboxWrite() {
  JsonDocument found;
  for (const Sent &s : fake::sent) {
    if (s.url.find(":commit") == std::string::npos) continue;
    JsonDocument doc;
    if (deserializeJson(doc, s.body.c_str(), DeserializationOption::NestingLimit(20))) continue;
    if (std::string(doc["writes"][0]["update"]["name"] | "").find("/outbox/") != std::string::npos) {
      found = doc;
    }
  }
  return found;
}

static void noticeGoesToThatPersonOnly() {
  twoOfEach();  // the alarm list is not used
  outboxAnswers(outboxRow("sam@example.test", "60111222333"));
  readNotices();
  for (int i = 0; i < 4; i++) serviceOutbox();
  CHECK(sentTo("emailjs.com") == 1);
  CHECK(sentTo("ultramsg.com") == 1);
  for (const Sent &s : fake::sent) {
    if (s.url.find("emailjs.com") != std::string::npos) {
      JsonDocument email;
      deserializeJson(email, s.body.c_str());
      CHECK(std::string(email["template_params"]["to_email"] | "") == "sam@example.test");
      CHECK(std::string(email["template_params"]["subject"] | "") == "Booking cancelled: B03");
    }
    if (s.url.find("ultramsg.com") != std::string::npos) {
      CHECK(s.body.find("&to=60111222333&") != std::string::npos);
    }
  }
  JsonDocument doc = lastOutboxWrite();
  JsonObjectConst w = doc["writes"][0];
  const std::string name = w["update"]["name"] | "";
  CHECK(name.find("/outbox/c-b1-660") != std::string::npos);
  CHECK(std::string(w["update"]["fields"]["status"]["stringValue"] | "") == "sent");
  CHECK(std::string(w["update"]["fields"]["email"]["stringValue"] | "") == "accepted");
  CHECK(std::string(w["update"]["fields"]["whatsapp"]["stringValue"] | "") == "accepted");
  for (int i = 0; i < OUTBOX; i++) CHECK(!outbox[i].used);
  // Still "waiting" in a stale answer: never sent twice.
  const size_t before = fake::sent.size();
  readNotices();
  for (int i = 0; i < 4; i++) serviceOutbox();
  CHECK(sentTo("emailjs.com") == 1);
  CHECK(fake::sent.size() == before + 1);  // only the query
}

static void noticeWithNoAddressIsSkipped() {
  outboxAnswers(outboxRow("", ""));
  readNotices();
  CHECK(sentTo("emailjs.com") == 0);
  CHECK(sentTo("ultramsg.com") == 0);
  JsonDocument doc = lastOutboxWrite();
  CHECK(std::string(doc["writes"][0]["update"]["fields"]["status"]["stringValue"] | "") ==
        "skipped");
}

// Odd and even weeks count from the week the semester starts in.
static void weeksCountFromTheSemesterStart() {
  CHECK(dayNumber("1970-01-01") == 0);
  CHECK(dayNumber("2026-11-23") == 20780);
  const int32_t from = dayNumber("2026-11-04");  // a Wednesday
  CHECK(semesterWeek(dayNumber("2026-11-02"), from) == 1);  // its Monday
  CHECK(semesterWeek(dayNumber("2026-11-08"), from) == 1);  // its Sunday
  CHECK(semesterWeek(dayNumber("2026-11-09"), from) == 2);
  CHECK(semesterWeek(dayNumber("2026-11-23"), from) == 4);
  CHECK(inWeek("odd", 1) && !inWeek("odd", 2));
  CHECK(inWeek("even", 4) && !inWeek("even", 3));
  CHECK(inWeek("", 3) && inWeek("all", 2));
}

// Only this week's classes reach the board; a closed day has none.
static void oddEvenWeeksAndClosedDays() {
  const std::string week =
      "{\"fields\":{\"entries\":{\"arrayValue\":{\"values\":["
      "{\"mapValue\":{\"fields\":{\"day\":{\"integerValue\":\"0\"},\"id\":{\"stringValue\":\"a\"},"
      "\"start\":{\"stringValue\":\"9:00 AM\"},\"end\":{\"stringValue\":\"11:00 AM\"},"
      "\"subject\":{\"stringValue\":\"Every week\"}}}},"
      "{\"mapValue\":{\"fields\":{\"day\":{\"integerValue\":\"0\"},\"id\":{\"stringValue\":\"b\"},"
      "\"start\":{\"stringValue\":\"1:00 PM\"},\"end\":{\"stringValue\":\"2:00 PM\"},"
      "\"subject\":{\"stringValue\":\"Odd\"},\"weeks\":{\"stringValue\":\"odd\"}}}},"
      "{\"mapValue\":{\"fields\":{\"day\":{\"integerValue\":\"0\"},\"id\":{\"stringValue\":\"c\"},"
      "\"start\":{\"stringValue\":\"3:00 PM\"},\"end\":{\"stringValue\":\"4:00 PM\"},"
      "\"subject\":{\"stringValue\":\"Even\"},\"weeks\":{\"stringValue\":\"even\"}}}}]}}}}";
  // The fake day 2026-11-23 is week 4 of a semester from 2026-11-04: even.
  const std::string semester = semesterRow(week, "2026-11-04", "2027-03-01");
  const auto serve = [semester](const std::string &holidays) {
    fake::server = [semester, holidays](const Sent &s, std::string *out) {
      *out = s.body.find("\"holidays\"") != std::string::npos ? holidays : semester;
      return 200;
    };
  };
  serve("[{\"readTime\":\"x\"}]");
  readWeek();
  CHECK(weekGot.size() == 2);
  if (weekGot.size() == 2) {
    CHECK(std::string(weekGot[0].session.id) == "a");
    CHECK(std::string(weekGot[1].session.id) == "c");
  }
  serve("[{\"document\":{\"name\":\"p/labs/lab-b03/holidays/h1\",\"fields\":{\"from\":{\"stringValue\":\"2026-11-20\"},"
        "\"to\":{\"stringValue\":\"2026-11-24\"},\"name\":{\"stringValue\":\"Deepavali\"}}}}]");
  readWeek();
  CHECK(weekGot.empty());
  serve("[{\"document\":{\"name\":\"p/labs/lab-b03/holidays/h1\",\"fields\":{\"from\":{\"stringValue\":\"2026-11-25\"},"
        "\"to\":{\"stringValue\":\"2026-11-25\"}}}}]");
  readWeek();
  CHECK(weekGot.size() == 2);  // closed another day
}

// In a demonstration the board leaves its record open for a person.
static void demoRecordsWaitForAPerson() {
  problemRecord[0] = "demo-sys-dht-2026-11-23-1007";
  answer(200, "{}");
  const size_t before = fake::sent.size();
  CHECK(sendRecovery(0));
  CHECK(fake::sent.size() == before);
  CHECK(problemRecord[0].isEmpty());
}

int main() {
  RUN(liveMatchesTheContract);
  RUN(cancelledClassesAreRead);
  RUN(dayNumbersGoAsIncrements);
  RUN(aFailedSendKeepsTheNumbers);
  RUN(courseCodeNamesTheClass);
  RUN(theSemesterThatCoversTodayCounts);
  RUN(weeksCountFromTheSemesterStart);
  RUN(oddEvenWeeksAndClosedDays);
  RUN(demoRecordsWaitForAPerson);
  RUN(recoveryOfAClosedRecordIsNotRepeated);
  RUN(noticeGoesToThatPersonOnly);
  RUN(noticeWithNoAddressIsSkipped);
  RUN(instanceIsTakenFromAPastedAddress);
  RUN(highAlarmGoesOutOnceOnBothChannels);
  RUN(failedChannelIsTriedThreeTimesThenMarkedFailed);
  RUN(onlyHighRecentAlarmsAreSent);
  RUN(switchedOffOrNobodyMeansNothingSent);
  RUN(newSensorProblemSendsOneEmail);
  RUN(keysAreSharedForTheOfflineMessage);
  RUN(recipientsAreReadAndChecked);
  RUN(historyIsCreateOnly);
  RUN(aRecordCarriesEverySecond);
  RUN(theDayKeepsAPeakBetweenTwoSamples);
  RUN(newAlertIsComplete);
  RUN(alertUpdateTouchesOnlyWhatTheRulesAllow);
  RUN(lostAnswerBecomesAnUpdate);
  RUN(failedAlertIsNotSaved);
  RUN(commandRunsOnce);
  RUN(keepOnCarriesItsMinutes);
  RUN(oldCommandIsIgnored);
  RUN(oldCommandIsNotReportedAsRefused);
  RUN(incompleteCommandIsRefused);
  RUN(roomCheckIsPassedOn);
  RUN(raiseHighIsPassedOn);
  RUN(raiseHighWithoutHowIsRefused);
  RUN(liveSaysTheLevel);
  RUN(closedWhileHighSaysWho);
  RUN(damagedAnswersChangeNothing);
  RUN(halfHoursBecomeBookings);
  RUN(aDayOfHalfHourBookingsFits);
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
