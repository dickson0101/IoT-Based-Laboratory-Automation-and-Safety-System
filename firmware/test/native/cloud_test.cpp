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
bool controllerNextAbsence(AbsenceRecord *) { return false; }
void controllerAbsenceSaved(const AbsenceRecord &) {}
bool controllerTakePhotoRequest() { return false; }
static bool closingWanted = false;
static int closingTaken = 0;
bool controllerClosingPhotoRequest() {
  const bool asked = closingWanted;
  closingWanted = false;
  return asked;
}
void controllerClosingPhotoTaken() { closingTaken++; }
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
  cancelledGot.clear();
  cancelledSet = 0;
  closingWanted = false;
  closingTaken = 0;
  closingAsked = false;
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
  // An ordinary photo does not replace it.
  fake::sent.clear();
  CHECK(sendPhoto(false));
  CHECK(photoDoc("alarm").isNull());
}

// A fake Groq that sees [items], and a Firestore that saves everything.
static void groqSees(const std::string &items, int groqCode = 200) {
  fake::server = [items, groqCode](const Sent &s, std::string *out) {
    if (s.url.find("api.groq.com") != std::string::npos) {
      JsonDocument answer;
      answer["choices"][0]["message"]["content"] = "{\"items\":" + items + "}";
      std::string text;
      serializeJson(answer, text);
      *out = text;
      return groqCode;
    }
    *out = "{}";
    return 200;
  };
}

static std::vector<JsonDocument> healthWrites() {
  std::vector<JsonDocument> found;
  for (const Sent &s : fake::sent) {
    if (s.url.find(":commit") == std::string::npos) continue;
    JsonDocument doc;
    if (deserializeJson(doc, s.body.c_str(), DeserializationOption::NestingLimit(20))) continue;
    if (std::string(doc["writes"][0]["update"]["name"] | "").find("/health/") != std::string::npos) {
      found.push_back(doc);
    }
  }
  return found;
}

// A5: the photo goes to Groq with the question; each thing it saw becomes an
// open health record; the lights are given back as soon as the photo is in.
static void closingCheckRecordsWhatAiSaw() {
  groqSees("[{\"what\":\"soldering iron\",\"where\":\"bench, left\",\"why\":\"left out\"},"
           "{\"what\":\"\"},{\"what\":\"bag\"}]");
  closingCheck();
  CHECK(closingTaken == 1);
  const Sent *groq = nullptr;
  for (const Sent &s : fake::sent) {
    if (s.url.find("api.groq.com") != std::string::npos) groq = &s;
  }
  CHECK(groq != nullptr);
  if (groq != nullptr) {
    JsonDocument body;
    CHECK(!deserializeJson(body, groq->body.c_str(), DeserializationOption::NestingLimit(20)));
    CHECK(std::string(body["model"] | "") == GROQ_VISION_MODEL);
    CHECK(std::string(body["messages"][0]["content"][1]["image_url"]["url"] | "") ==
          "data:image/jpeg;base64,QUJD");
    CHECK(std::string(body["messages"][0]["content"][0]["text"] | "").find("closing") !=
          std::string::npos);
  }
  // The photo and the result, for the Camera page.
  JsonDocument closing = photoDoc("closing");
  CHECK(std::string(closing["fields"]["result"]["stringValue"] | "") == "found");
  CHECK(closing["fields"]["items"]["arrayValue"]["values"].size() == 2);
  CHECK(std::string(closing["fields"]["items"]["arrayValue"]["values"][0]["stringValue"] | "") ==
        "Soldering iron (bench, left)");
  CHECK(std::string(closing["fields"]["jpeg"]["bytesValue"] | "") == "QUJD");
  const std::vector<JsonDocument> writes = healthWrites();
  CHECK(writes.size() == 2);  // the empty one is skipped
  if (writes.size() == 2) {
    JsonObjectConst w = writes[0]["writes"][0];
    CHECK(std::string(w["update"]["name"] | "").find("/health/ai-close-2026-11-23-0") !=
          std::string::npos);
    JsonObjectConst f = w["update"]["fields"];
    CHECK(std::string(f["location"]["stringValue"] | "") == "Soldering iron (bench, left)");
    CHECK(std::string(f["source"]["stringValue"] | "") == "system");
    CHECK(std::string(f["status"]["stringValue"] | "") == "open");
    CHECK(std::string(f["note"]["stringValue"] | "").find("Closing check (AI): left out") == 0);
    CHECK(w["currentDocument"]["exists"] == false);
    CHECK(std::string(writes[1]["writes"][0]["update"]["fields"]["location"]["stringValue"] | "") ==
          "Bag");
  }
}

static void closingCheckWithoutAnAnswerSavesNothing() {
  groqSees("[]", 503);
  closingCheck();
  CHECK(closingTaken == 1);
  CHECK(healthWrites().empty());
  // The photo is still kept, saying AI did not answer.
  CHECK(std::string(photoDoc("closing")["fields"]["result"]["stringValue"] | "") == "unavailable");
}

static void closingCheckInDemoIsMarked() {
  board.demo = true;
  groqSees("[{\"what\":\"multimeter\",\"why\":\"left on\"}]");
  closingCheck();
  const std::vector<JsonDocument> writes = healthWrites();
  CHECK(writes.size() == 1);
  if (writes.size() == 1) {
    JsonObjectConst w = writes[0]["writes"][0];
    CHECK(std::string(w["update"]["name"] | "").find("/health/demo-ai-close-") != std::string::npos);
    CHECK(w["update"]["fields"]["demo"]["booleanValue"] == true);
    CHECK(std::string(w["update"]["fields"]["note"]["stringValue"] | "").rfind("Demo: ", 0) == 0);
  }
}

// The request waits for the lights, then runs once inside the normal loop.
static void closingRequestRunsAfterTheLightsSettle() {
  fake::online = true;
  groqSees("[]");
  closingWanted = true;
  cloudService();
  CHECK(closingTaken == 0);
  fake::ms += CLOSING_SETTLE_MS;
  cloudService();
  CHECK(closingTaken == 1);
  cloudService();
  CHECK(closingTaken == 1);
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
  return e;
}

static void instanceIsTakenFromAPastedAddress() {
  char id[24];
  CHECK(ultraMsgInstance(id));
  CHECK(std::string(id) == "instance123456");
}

static void confirmedAlarmGoesOutOnceOnBothChannels() {
  twoOfEach();
  servicesAccept();
  const LabEvent e = confirmedSmoke();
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
  CHECK(std::string(email["template_params"]["subject"] | "").find("Smoke alarm") == 0);
  CHECK(std::string(email["template_params"]["message"] | "").find("2300 mV") != std::string::npos);
  CHECK(std::string(email["accessToken"] | "") == "private-test");
  bool whatsappToInstance = false, formBody = false;
  for (const Sent &s : fake::sent) {
    if (s.url == "https://api.ultramsg.com/instance123456/messages/chat") whatsappToInstance = true;
    if (s.body.find("token=token-test&to=60123456789&body=Smoke%20alarm") == 0) formBody = true;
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
}

static void onlyConfirmedRecentAlarmsAreSent() {
  twoOfEach();
  servicesAccept();
  LabEvent suspected = someEvent();
  suspected.confirmedAt = 0;
  queueAlarm(suspected);
  LabEvent old = confirmedSmoke();
  strcpy(old.id, "old");
  old.occurredAt = static_cast<uint32_t>(fake::now(nullptr)) - NOTIFY_MAX_AGE_S - 60;
  queueAlarm(old);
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
  answer(200,
         "{\"fields\":{\"entries\":{\"arrayValue\":{\"values\":["
         "{\"mapValue\":{\"fields\":{\"day\":{\"integerValue\":\"0\"},\"id\":{\"stringValue\":\"a\"},"
         "\"start\":{\"stringValue\":\"9:00 AM\"},\"end\":{\"stringValue\":\"11:00 AM\"},"
         "\"subject\":{\"stringValue\":\"Embedded Systems\"},\"code\":{\"stringValue\":\"EEE3013\"}}}},"
         "{\"mapValue\":{\"fields\":{\"day\":{\"integerValue\":\"1\"},\"id\":{\"stringValue\":\"b\"},"
         "\"start\":{\"stringValue\":\"9:00 AM\"},\"end\":{\"stringValue\":\"11:00 AM\"},"
         "\"subject\":{\"stringValue\":\"Networks\"}}}}]}}}}");
  readWeek();
  CHECK(weekGot.size() == 2);
  if (weekGot.size() == 2) {
    CHECK(std::string(weekGot[0].session.title) == "EEE3013");
    CHECK(std::string(weekGot[1].session.title) == "Networks");
  }
}

// Outside the semester the weekly classes are not passed on.
static void noClassesOutsideTheSemester() {
  const std::string week =
      "{\"fields\":{\"entries\":{\"arrayValue\":{\"values\":["
      "{\"mapValue\":{\"fields\":{\"day\":{\"integerValue\":\"0\"},\"id\":{\"stringValue\":\"a\"},"
      "\"start\":{\"stringValue\":\"9:00 AM\"},\"end\":{\"stringValue\":\"11:00 AM\"},"
      "\"subject\":{\"stringValue\":\"Embedded Systems\"}}}}]}}}}";
  answer(200, week);
  strcpy(semesterFrom, "2026-12-01");  // the fake day is 2026-11-23
  strcpy(semesterTo, "2027-03-31");
  readWeek();
  CHECK(weekGot.empty());
  strcpy(semesterFrom, "2026-09-01");
  strcpy(semesterTo, "2026-12-20");
  readWeek();
  CHECK(weekGot.size() == 1);
  semesterFrom[0] = semesterTo[0] = '\0';
  readWeek();
  CHECK(weekGot.size() == 1);
}

// The day's numbers go as increments, so nothing is counted twice.
static void dayNumbersGoAsIncrements() {
  board.temperature = 26;
  board.humidity = 60;
  board.lux = 300;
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

int main() {
  RUN(liveMatchesTheContract);
  RUN(closingCheckRecordsWhatAiSaw);
  RUN(cancelledClassesAreRead);
  RUN(dayNumbersGoAsIncrements);
  RUN(aFailedSendKeepsTheNumbers);
  RUN(noClassesOutsideTheSemester);
  RUN(courseCodeNamesTheClass);
  RUN(instanceIsTakenFromAPastedAddress);
  RUN(confirmedAlarmGoesOutOnceOnBothChannels);
  RUN(failedChannelIsTriedThreeTimesThenMarkedFailed);
  RUN(onlyConfirmedRecentAlarmsAreSent);
  RUN(switchedOffOrNobodyMeansNothingSent);
  RUN(newSensorProblemSendsOneEmail);
  RUN(recipientsAreReadAndChecked);
  RUN(closingCheckWithoutAnAnswerSavesNothing);
  RUN(closingCheckInDemoIsMarked);
  RUN(closingRequestRunsAfterTheLightsSettle);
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
