// The documents are described in the app repository's docs/data-contract.md.
#include "cloud.h"

#include <ArduinoJson.h>
#include <HTTPClient.h>
#include <WiFi.h>
#include <WiFiClientSecure.h>
#include <time.h>

#include "camera.h"
#include "config.h"
#include "controller.h"
#include "secrets.h"

namespace {

String idToken;
uint32_t tokenAt = 0;
uint32_t signInTriedAt = 0;
bool signInTried = false;

struct Timer {
  uint32_t last;
  bool ran;
  bool due(uint32_t every) const { return !ran || millis() - last >= every; }
  void done() {
    last = millis();
    ran = true;
  }
};

Timer liveTimer, historyTimer, photoTimer, commandTimer, scheduleTimer, uploadTimer;
uint32_t sentRevision = 0xFFFFFFFF;
int32_t scheduleDay = -1;
bool motionForLive = false, motionForHistory = false;
bool alarmPhotoWaiting = false;

const int COMMAND_KEYS = 8;
const char *const KEYS[COMMAND_KEYS] = {"slot1", "slot2",   "slot3",     "slot4",
                                        "slot5", "allAuto", "roomCheck", "demo"};
struct Handled {
  char id[40];
  bool accepted;
  // False for a request dropped as too old (for example one already handled
  // before a restart): it is not reported, so the app keeps its last answer.
  bool reported;
};
Handled handled[COMMAND_KEYS];

bool configured() { return strncmp(FIREBASE_API_KEY, "PUT_", 4) != 0; }

using lab::copyText;

// --- HTTPS ------------------------------------------------------------------

int request(const char *method, const String &url, const String &body, String &response,
            bool withToken) {
  WiFiClientSecure client;
  // No certificate check (a limitation noted in the report).
  client.setInsecure();
  client.setHandshakeTimeout(8);
  HTTPClient http;
  http.setConnectTimeout(5000);
  http.setTimeout(8000);
  if (!http.begin(client, url)) return -1;
  http.addHeader("Content-Type", "application/json");
  if (withToken) http.addHeader("Authorization", "Bearer " + idToken);
  const int code = http.sendRequest(method, body);
  response = code > 0 ? http.getString() : String();
  http.end();
  return code;
}

bool signIn() {
  if (!idToken.isEmpty() && millis() - tokenAt < TOKEN_LIFETIME_MS) return true;
  if (signInTried && millis() - signInTriedAt < RETRY_EVERY_MS) return false;
  signInTried = true;
  signInTriedAt = millis();

  JsonDocument doc;
  doc["email"] = DEVICE_EMAIL;
  doc["password"] = DEVICE_PASSWORD;
  doc["returnSecureToken"] = true;
  String body, response;
  serializeJson(doc, body);
  const int code = request(
      "POST",
      String("https://identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=") +
          FIREBASE_API_KEY,
      body, response, false);
  JsonDocument result;
  if (code != 200 || deserializeJson(result, response) || !result["idToken"].is<const char *>()) {
    Serial.printf("Firebase sign-in failed (%d)\n", code);
    return false;
  }
  idToken = result["idToken"].as<const char *>();
  tokenAt = millis();
  Serial.println("Firebase sign-in OK");
  return true;
}

String database() {
  return String("projects/") + FIREBASE_PROJECT_ID + "/databases/(default)/documents";
}
String labPath() { return database() + "/labs/" + LAB_ID; }
String apiUrl(const String &name) { return "https://firestore.googleapis.com/v1/" + name; }

int call(const char *method, const String &url, const String &body, String &response) {
  if (!signIn()) return -1;
  const int code = request(method, url, body, response, true);
  if (code == 401) idToken = "";
  return code;
}

// 200 and valid JSON, or false. A damaged answer changes nothing.
bool getJson(const char *method, const String &url, const String &body, JsonDocument &doc,
             int *codeOut = nullptr) {
  String response;
  const int code = call(method, url, body, response);
  if (codeOut != nullptr) *codeOut = code;
  if (code != 200) return false;
  // The default limit of 10 levels is one away from a timetable answer.
  if (deserializeJson(doc, response, DeserializationOption::NestingLimit(20))) {
    Serial.println("Ignored an incomplete answer from Firestore");
    return false;
  }
  return true;
}

// --- Firestore values -------------------------------------------------------

String timestamp(time_t t) {
  struct tm utc;
  gmtime_r(&t, &utc);
  char out[25];
  strftime(out, sizeof(out), "%Y-%m-%dT%H:%M:%SZ", &utc);
  return String(out);
}

// "2026-11-22T12:34:56.123Z" to UTC seconds; 0 if it is something else.
time_t parseTimestamp(const char *value) {
  int y, m, d, hh, mm, ss;
  if (value == nullptr || sscanf(value, "%d-%d-%dT%d:%d:%d", &y, &m, &d, &hh, &mm, &ss) != 6) {
    return 0;
  }
  if (m <= 2) {
    y -= 1;
    m += 12;
  }
  const long days = 365L * y + y / 4 - y / 100 + y / 400 + (153 * (m - 3) + 2) / 5 + d - 719469L;
  return static_cast<time_t>(days) * 86400 + hh * 3600 + mm * 60 + ss;
}

void putNumber(JsonObject fields, const char *name, float value) {
  if (isnan(value)) {
    fields[name]["nullValue"] = nullptr;
  } else {
    fields[name]["doubleValue"] = value;
  }
}
void putInt(JsonObject fields, const char *name, long value) {
  fields[name]["integerValue"] = String(value);
}
void putBool(JsonObject fields, const char *name, bool value) {
  fields[name]["booleanValue"] = value;
}
void putText(JsonObject fields, const char *name, const char *value) {
  // A copy: the strings often live in a struct that is gone before sending.
  fields[name]["stringValue"] = String(value);
}
void putTime(JsonObject fields, const char *name, time_t value) {
  fields[name]["timestampValue"] = timestamp(value);
}

const char *getText(JsonVariantConst value) { return value["stringValue"] | ""; }
long getInt(JsonVariantConst value, long fallback) {
  if (value["integerValue"].is<const char *>()) return atol(value["integerValue"].as<const char *>());
  if (value["doubleValue"].is<double>()) return lround(value["doubleValue"].as<double>());
  return fallback;
}

void putCauses(JsonObject fields, uint8_t causes) {
  JsonArray values = fields["causes"]["arrayValue"]["values"].to<JsonArray>();
  if (causes & lab::kCauseSmoke) values.add<JsonObject>()["stringValue"] = "smoke";
  if (causes & lab::kCauseHeat) values.add<JsonObject>()["stringValue"] = "heat";
}

// One write through commit, the only REST call that can fill in server time.
struct Write {
  JsonDocument doc;
  JsonObject write;
  JsonObject fields;

  explicit Write(const String &name) {
    write = doc["writes"].to<JsonArray>().add<JsonObject>();
    JsonObject update = write["update"].to<JsonObject>();
    update["name"] = name;
    fields = update["fields"].to<JsonObject>();
  }
  void onlyIfNew() { write["currentDocument"]["exists"] = false; }
  void onlyIfThere() { write["currentDocument"]["exists"] = true; }
  void serverTime(const char *field) {
    JsonObject transform = write["updateTransforms"].to<JsonArray>().add<JsonObject>();
    transform["fieldPath"] = field;
    transform["setToServerValue"] = "REQUEST_TIME";
  }
  int send() {
    String body, response;
    serializeJson(doc, body);
    const int code = call("POST", apiUrl(database()) + ":commit", body, response);
    if (code != 200 && code != 409) {
      Serial.printf("Firestore write failed (%d): %s\n", code, response.substring(0, 160).c_str());
    }
    return code;
  }
};

// --- Uploads ----------------------------------------------------------------

const char *safetyName(lab::SafetyState state) {
  switch (state) {
    case lab::SafetyState::Suspected: return "suspected";
    case lab::SafetyState::Confirmed: return "confirmed";
    case lab::SafetyState::Clear: return "clear";
    default: return "normal";
  }
}

const char *kindName(lab::Kind kind) {
  return kind == lab::Kind::Light ? "light" : (kind == lab::Kind::Cooling ? "cooling" : "none");
}

bool sendLive(const Status &s) {
  Write w(labPath() + "/status/live");
  JsonObject f = w.fields;
  putInt(f, "schema", 2);
  putNumber(f, "temperatureC", s.temperature);
  putNumber(f, "humidityPercent", s.humidity);
  putNumber(f, "lightLux", s.lux < 0 ? NAN : s.lux);
  putInt(f, "smokeMilliVolts", s.smokeMv);
  putBool(f, "pirMotion", motionForLive);
  putBool(f, "radarPresent", s.present);
  putBool(f, "occupied", s.occupied);

  JsonObject safety = f["safety"]["mapValue"]["fields"].to<JsonObject>();
  putText(safety, "state", safetyName(s.safety));
  putBool(safety, "warmingUp", s.warmingUp);
  putBool(safety, "fault", s.fault);
  putBool(safety, "canCheck", s.canCheck);
  putText(safety, "eventId", s.eventId);
  putCauses(safety, s.causes);

  JsonObject slots = f["slots"]["mapValue"]["fields"].to<JsonObject>();
  for (int i = 0; i < lab::kSlots; i++) {
    JsonObject slot = slots[String(i + 1)]["mapValue"]["fields"].to<JsonObject>();
    putBool(slot, "on", s.on[i]);
    putText(slot, "mode", s.manual[i] ? "manual" : "auto");
    putText(slot, "reason", lab::reasonName(s.reason[i]));
    putText(slot, "kind", kindName(s.kind[i]));
  }

  JsonObject demo = f["demo"]["mapValue"]["fields"].to<JsonObject>();
  putBool(demo, "active", s.demo);
  if (s.demo) {
    putTime(demo, "until", time(nullptr) + s.demoSecondsLeft);
    putInt(demo, "minute", s.demoMinute);
  }

  JsonObject last = f["lastCommands"]["mapValue"]["fields"].to<JsonObject>();
  for (int i = 0; i < COMMAND_KEYS; i++) {
    if (handled[i].id[0] == '\0' || !handled[i].reported) continue;
    JsonObject one = last[KEYS[i]]["mapValue"]["fields"].to<JsonObject>();
    putText(one, "id", handled[i].id);
    putBool(one, "accepted", handled[i].accepted);
  }

  putInt(f, "wifiRssi", WiFi.RSSI());
  putText(f, "cameraUrl", ("http://" + WiFi.localIP().toString() + "/capture").c_str());
  putTime(f, "occurredAt", time(nullptr));
  w.serverTime("updatedAt");
  return w.send() == 200;
}

bool sendHistory(const Status &s) {
  const time_t now = time(nullptr);
  Write w(labPath() + "/readings/r" + String(static_cast<unsigned long>(now)));
  w.onlyIfNew();
  JsonObject f = w.fields;
  putNumber(f, "temperatureC", s.temperature);
  putNumber(f, "humidityPercent", s.humidity);
  putNumber(f, "lightLux", s.lux < 0 ? NAN : s.lux);
  putInt(f, "smokeMilliVolts", s.smokeMv);
  putBool(f, "pirMotion", motionForHistory);
  putBool(f, "radarPresent", s.present);
  JsonObject outputs = f["outputs"]["mapValue"]["fields"].to<JsonObject>();
  for (int i = 0; i < lab::kSlots; i++) outputs[String(i + 1)]["booleanValue"] = s.on[i];
  if (s.demo) putBool(f, "demo", true);
  putTime(f, "recordedAt", now);
  w.serverTime("receivedAt");
  const int code = w.send();
  return code == 200 || code == 409;
}

const char *stageName(Stage stage) {
  switch (stage) {
    case Stage::Suspected: return "suspected";
    case Stage::Confirmed: return "confirmed";
    case Stage::Clear: return "clear";
    case Stage::Dismissed: return "dismissed";
    case Stage::Checked: return "checked";
    case Stage::Fault: return "fault";
    default: return "recovered";
  }
}

const char *outcomeName(Outcome outcome) {
  return outcome == Outcome::Real ? "real" : (outcome == Outcome::False ? "false" : "test");
}

// The fields the board may change after an event exists.
void putProgress(JsonObject f, const LabEvent &e, JsonArray mask) {
  const bool masked = !mask.isNull();
  putText(f, "stage", stageName(e.stage));
  putCauses(f, e.causes);
  if (masked) {
    mask.add("stage");
    mask.add("causes");
  }
  if (e.confirmedAt) {
    putTime(f, "confirmedAt", e.confirmedAt);
    if (masked) mask.add("confirmedAt");
  }
  if (e.clearedAt) {
    putTime(f, "clearedAt", e.clearedAt);
  } else if (e.stage == Stage::Confirmed) {
    f["clearedAt"]["nullValue"] = nullptr;  // it came back
  }
  if (masked && (e.clearedAt || e.stage == Stage::Confirmed)) mask.add("clearedAt");
  if (e.closedAt) {
    putTime(f, "closedAt", e.closedAt);
    if (masked) mask.add("closedAt");
  }
  if (e.outcome != Outcome::None) {
    putText(f, "outcome", outcomeName(e.outcome));
    putText(f, "checkedBy", e.checkedBy);
    if (masked) {
      mask.add("outcome");
      mask.add("checkedBy");
    }
  }
}

int updateEvent(const LabEvent &e) {
  Write w(labPath() + "/alerts/" + e.id);
  w.onlyIfThere();
  putProgress(w.fields, e, w.write["updateMask"]["fieldPaths"].to<JsonArray>());
  return w.send();
}

bool sendEvent(const LabEvent &e) {
  if (e.created) {
    const int code = updateEvent(e);
    // 404: removed from the database by hand, so it is written again.
    if (code != 404) return code == 200;
  }
  Write w(labPath() + "/alerts/" + e.id);
  w.onlyIfNew();
  JsonObject f = w.fields;
  putInt(f, "schema", 2);
  const char *category = e.category == Category::Safety
                             ? "safety"
                             : (e.category == Category::Temperature ? "temperature" : "connectivity");
  putText(f, "category", category);
  const char *title = e.category == Category::Safety
                          ? "Smoke detected"
                          : (e.category == Category::Temperature ? "Temperature danger"
                                                                 : "Smoke sensor fault");
  putText(f, "title", title);
  putTime(f, "occurredAt", e.occurredAt);
  if (e.demo) putBool(f, "demo", true);
  putInt(f, "smokeMilliVolts", e.smokeMv);
  putNumber(f, "temperatureC", e.temperature);
  putProgress(f, e, JsonArray());
  w.serverTime("receivedAt");
  const int code = w.send();
  if (code == 200) return true;
  // An earlier try got through but its answer was lost: it is an update now.
  if (code == 409 || code == 403 || code == 400) return updateEvent(e) == 200;
  return false;
}

bool sendAbsence(const AbsenceRecord &a) {
  char day[11];
  formatDay(a.day, day);
  // The database rules look bookings' records up by exactly these ids.
  String id = String(a.demo ? "demo-" : "") + day + "_" + a.session.id + (a.arrived ? "_arrived" : "");
  for (size_t i = 0; i < id.length(); i++) {
    if (!isalnum(static_cast<unsigned char>(id[i])) && id[i] != '-' && id[i] != '_') id[i] = '-';
  }
  Write w(labPath() + "/attendance/" + id);
  w.onlyIfNew();
  putText(w.fields, "date", day);
  putText(w.fields, "sessionId", a.session.id);
  putText(w.fields, "title", a.session.title);
  putInt(w.fields, "start", a.session.start);
  putInt(w.fields, "end", a.session.end);
  putText(w.fields, "result", !a.session.booking ? "noShow" : (a.arrived ? "arrived" : "notArrived"));
  if (a.demo) putBool(w.fields, "demo", true);
  w.serverTime("receivedAt");
  const int code = w.send();
  if (code == 200 || code == 409) return true;
  // An existing record counts as a forbidden update, so look for it.
  String response;
  return code > 0 &&
         call("GET", apiUrl(labPath() + "/attendance/" + id), "", response) == 200;
}

// The record each problem last opened, so its recovery can close it.
String problemRecord[lab::kProblems];

// One record per problem per day, however often it comes and goes. In demo
// mode every problem is a record of its own, marked as a demonstration, so
// it can be shown again the same day.
bool sendProblem(int problem) {
  const time_t now = time(nullptr);
  char day[11];
  formatDay(labDay(now), day);
  const bool demo = controllerSnapshot().demo;
  String id = String(demo ? "demo-sys-" : "sys-") + lab::problemKey(problem) + "-" + day;
  if (demo) {
    char clock[8];
    const long minute = static_cast<long>(((now + LAB_UTC_OFFSET_S) % 86400) / 60);
    snprintf(clock, sizeof(clock), "-%02ld%02ld", minute / 60, minute % 60);
    id += clock;
  }
  const String note = demo ? String("Demo: ") + lab::problemDemoNote(problem)
                           : String(lab::problemNote(problem));
  Write w(labPath() + "/health/" + id);
  w.onlyIfNew();
  putText(w.fields, "source", "system");
  putText(w.fields, "location", lab::problemSensor(problem));
  putText(w.fields, "note", note.c_str());
  putText(w.fields, "status", "open");
  if (demo) putBool(w.fields, "demo", true);
  w.serverTime("createdAt");
  const int code = w.send();
  String response;
  const bool saved = code == 200 || code == 409 ||
                     (code > 0 && call("GET", apiUrl(labPath() + "/health/" + id), "", response) == 200);
  if (saved) problemRecord[problem] = id;
  return saved;
}

// The sensor works again: its record is closed by the board and kept as
// history. A record from before a restart is not known, and stays open for
// a person to close.
bool sendRecovery(int problem) {
  if (problemRecord[problem].isEmpty()) return true;
  Write w(labPath() + "/health/" + problemRecord[problem]);
  w.onlyIfThere();
  // Only these change; what was found stays as it was.
  JsonArray mask = w.write["updateMask"]["fieldPaths"].to<JsonArray>();
  mask.add("status");
  mask.add("fixedBy");
  putText(w.fields, "status", "fixed");
  putText(w.fields, "fixedBy", "the board, when the sensor worked again");
  w.serverTime("fixedAt");
  const int code = w.send();
  if (code != 200) return false;
  problemRecord[problem] = "";
  return true;
}

bool sendPhoto(bool alarm) {
  Photo photo;
  if (!cameraTakePhoto(alarm, &photo)) return false;
  // By hand, so the photo is not copied into a JSON document as well.
  String body;
  body.reserve(strlen(photo.base64) + 320);
  body += "{\"fields\":{\"jpeg\":{\"bytesValue\":\"";
  body += photo.base64;
  body += "\"},\"width\":{\"integerValue\":\"" + String(photo.width) + "\"}";
  body += ",\"height\":{\"integerValue\":\"" + String(photo.height) + "\"}";
  body += ",\"capturedAt\":{\"timestampValue\":\"" + timestamp(photo.takenAt) + "\"}}}";
  free(photo.base64);
  String response;
  const int code = call("PATCH",  // The mask keeps the answer from carrying the whole photo back.
                        apiUrl(labPath() + "/camera/latest") + "?mask.fieldPaths=width", body, response);
  if (code != 200) Serial.printf("Photo upload failed (%d)\n", code);
  return code == 200;
}

// --- Downloads --------------------------------------------------------------

// Returns true if a request was handled, so the result is reported at once.
bool readCommands() {
  JsonDocument doc;
  if (!getJson("GET", apiUrl(labPath() + "/control/commands"), "", doc)) return false;
  const time_t now = time(nullptr);
  bool any = false;
  for (int i = 0; i < COMMAND_KEYS; i++) {
    JsonObjectConst c = doc["fields"][KEYS[i]]["mapValue"]["fields"];
    if (c.isNull()) continue;
    const char *id = getText(c["id"]);
    char known[sizeof(handled[i].id)];
    copyText(known, id, sizeof(known));
    if (id[0] == '\0' || strcmp(handled[i].id, known) == 0) continue;
    copyText(handled[i].id, id, sizeof(handled[i].id));
    handled[i].accepted = false;
    handled[i].reported = false;

    // Old requests are dropped, so a restart replays nothing.
    const time_t at = parseTimestamp(c["at"]["timestampValue"] | "");
    const long age = static_cast<long>(now - at);
    if (at == 0 || age > COMMAND_MAX_AGE_S || age < -COMMAND_MAX_AGE_S) continue;
    handled[i].reported = true;

    if (i < lab::kSlots) {
      const char *mode = getText(c["mode"]);
      if (strcmp(mode, "auto") == 0) {
        handled[i].accepted = requestSlot(i, false, false);
      } else if (strcmp(mode, "manual") == 0 && c["on"]["booleanValue"].is<bool>()) {
        handled[i].accepted = requestSlot(i, true, c["on"]["booleanValue"].as<bool>());
      }
    } else if (i == 5) {
      requestAllAutomatic();
      handled[i].accepted = true;
    } else if (i == 7) {
      if (c["on"]["booleanValue"].is<bool>()) {
        handled[i].accepted = requestDemo(c["on"]["booleanValue"].as<bool>(),
                                          static_cast<int16_t>(getInt(c["minute"], -1)));
      }
    } else {
      const char *value = getText(c["outcome"]);
      Outcome outcome = Outcome::None;
      if (strcmp(value, "real") == 0) outcome = Outcome::Real;
      if (strcmp(value, "false") == 0) outcome = Outcome::False;
      if (strcmp(value, "test") == 0) outcome = Outcome::Test;
      handled[i].accepted =
          requestRoomCheck(getText(c["eventId"]), outcome, getText(c["byName"]));
    }
    Serial.printf("<< %s: %s\n", KEYS[i], handled[i].accepted ? "done" : "refused");
    any = true;
  }
  return any;
}

void readDevices() {
  JsonDocument doc;
  if (!getJson("GET", apiUrl(labPath() + "/devices?pageSize=20"), "", doc)) return;
  JsonArrayConst list = doc["documents"];
  if (list.isNull() || list.size() == 0) return;  // keep what is known
  DeviceInfo devices[lab::kSlots];
  memset(devices, 0, sizeof(devices));
  for (JsonObjectConst d : list) {
    JsonObjectConst f = d["fields"];
    const long slot = getInt(f["slot"], 0);
    if (slot < 1 || slot > lab::kSlots) continue;
    DeviceInfo &info = devices[slot - 1];
    info.kind = strcmp(getText(f["kind"]), "cooling") == 0 ? lab::Kind::Cooling : lab::Kind::Light;
    copyText(info.name, getText(f["name"]), sizeof(info.name));
  }
  controllerSetDevices(devices);
}

void readWeek() {
  static WeekEntry week[MAX_WEEK];
  JsonDocument doc;
  int code = 0;
  memset(week, 0, sizeof(week));
  int count = 0;
  if (getJson("GET", apiUrl(labPath() + "/timetable/week"), "", doc, &code)) {
    for (JsonObjectConst value : doc["fields"]["entries"]["arrayValue"]["values"].as<JsonArrayConst>()) {
      if (count >= MAX_WEEK) {
        Serial.println("Timetable too long: some classes are not on the board");
        break;
      }
      JsonObjectConst f = value["mapValue"]["fields"];
      const long day = getInt(f["day"], -1);
      const int start = lab::minutesOf(getText(f["start"]));
      const int end = lab::minutesOf(getText(f["end"]));
      if (day < 0 || day > 6 || start < 0 || end <= start) continue;
      WeekEntry &entry = week[count++];
      entry.day = static_cast<uint8_t>(day);
      copyText(entry.session.id, getText(f["id"]), sizeof(entry.session.id));
      copyText(entry.session.title, getText(f["subject"]), sizeof(entry.session.title));
      entry.session.start = static_cast<int16_t>(start);
      entry.session.end = static_cast<int16_t>(end);
    }
  } else if (code != 404) {
    return;  // keep the saved copy
  }
  controllerSetWeek(week, count);
}

void readBookings(int32_t day) {
  char date[11];
  formatDay(day, date);
  JsonDocument query;
  JsonObject q = query["structuredQuery"].to<JsonObject>();
  q["from"].to<JsonArray>().add<JsonObject>()["collectionId"] = "bookings";
  JsonObject filter = q["where"]["fieldFilter"].to<JsonObject>();
  filter["field"]["fieldPath"] = "date";
  filter["op"] = "EQUAL";
  filter["value"]["stringValue"] = date;
  String body;
  serializeJson(query, body);

  JsonDocument doc;
  if (!getJson("POST", apiUrl(labPath()) + ":runQuery", body, doc)) return;

  // Half-hour documents back into bookings.
  const char *ids[48] = {}, *titles[48] = {};
  for (JsonObjectConst row : doc.as<JsonArrayConst>()) {
    JsonObjectConst f = row["document"]["fields"];
    if (f.isNull()) continue;
    const long slot = getInt(f["slot"], -1);
    if (slot < 0 || slot >= 48) continue;
    ids[slot] = getText(f["bookingId"]);
    titles[slot] = getText(f["purpose"]);
  }
  static lab::Session list[MAX_BOOKINGS];
  memset(list, 0, sizeof(list));
  int count = 0;
  for (int slot = 0; slot < 48; slot++) {
    if (ids[slot] == nullptr) continue;
    if (slot > 0 && ids[slot - 1] != nullptr && count > 0 &&
        strcmp(ids[slot - 1], ids[slot]) == 0) {
      list[count - 1].end += 30;
      continue;
    }
    if (count >= MAX_BOOKINGS) break;
    lab::Session &s = list[count++];
    copyText(s.id, ids[slot], sizeof(s.id));
    copyText(s.title, titles[slot], sizeof(s.title));
    s.start = static_cast<int16_t>(slot * 30);
    s.end = static_cast<int16_t>(slot * 30 + 30);
    s.booking = true;
  }
  controllerSetBookings(day, list, count);
}

void readSettings() {
  JsonDocument doc;
  int code = 0;
  lab::AutomationSettings s = lab::defaultSettings();
  if (getJson("GET", apiUrl(labPath() + "/settings/lab"), "", doc, &code)) {
    JsonObjectConst f = doc["fields"];
    s.vacancyMinutes = constrain(getInt(f["vacancyMinutes"], 15), 1L, 120L);
    s.preparationMinutes = constrain(getInt(f["preparationMinutes"], 15), 0L, 60L);
    // Within the limits whatever the database says; see lab_safety.h.
    s.smokeAlarmMv = static_cast<int16_t>(constrain(getInt(f["smokeAlarmMv"], lab::kSmokeSuspectMv),
                                                    static_cast<long>(lab::kSmokeLevelMinMv),
                                                    static_cast<long>(lab::kSmokeLevelMaxMv)));
    s.heatAlarmC = static_cast<int16_t>(constrain(getInt(f["heatAlarmC"], 45L),
                                                  static_cast<long>(lab::kHeatLevelMinC),
                                                  static_cast<long>(lab::kHeatLevelMaxC)));
  } else if (code != 404) {
    return;
  }
  controllerSetSettings(s);
}

// --- Wi-Fi ------------------------------------------------------------------

void keepWifi() {
  static uint32_t offlineSince = 0, lastTry = 0;
  static bool wasOnline = false, scanned = false;
  const uint32_t now = millis();
  if (WiFi.status() == WL_CONNECTED) {
    if (!wasOnline) Serial.printf("Wi-Fi connected, IP %s\n", WiFi.localIP().toString().c_str());
    wasOnline = true;
    offlineSince = 0;
    return;
  }
  wasOnline = false;
  if (offlineSince == 0) offlineSince = lastTry = now | 1;
  if (now - lastTry < 20000) return;
  lastTry = now;
  WiFi.disconnect();
  if (!scanned) {
    // Once: tells "hotspot invisible" (5 GHz) apart from "refused".
    scanned = true;
    delay(100);
    const int found = WiFi.scanNetworks();
    Serial.printf("Wi-Fi not connected; %d networks in range\n", found);
    for (int i = 0; i < found; i++) {
      Serial.printf("  \"%s\" %d dBm\n", WiFi.SSID(i).c_str(), WiFi.RSSI(i));
    }
    WiFi.scanDelete();
  }
  WiFi.begin(WIFI_SSID, WIFI_PASSWORD);
}

}  // namespace

void cloudBegin() {
  WiFi.mode(WIFI_STA);
  WiFi.setAutoReconnect(true);
  WiFi.begin(WIFI_SSID, WIFI_PASSWORD);
  configTime(0, 0, "pool.ntp.org", "time.google.com");
  if (!configured()) Serial.println("Firebase not set up: fill in include/secrets.h");
}

// One pass. Alarms first, then requests, then the rest.
void cloudService() {
  keepWifi();
  const Status first = controllerSnapshot();
  if (first.motion) motionForLive = motionForHistory = true;
  if (controllerTakePhotoRequest()) alarmPhotoWaiting = true;
  if (WiFi.status() != WL_CONNECTED || !configured() || !clockIsSet() || !signIn()) return;

  if (uploadTimer.due(1000)) {
    uploadTimer.done();
    static LabEvent event;
    static uint32_t failedAt = 0;
    if ((failedAt == 0 || millis() - failedAt >= RETRY_EVERY_MS) && controllerNextEvent(&event)) {
      if (sendEvent(event)) {
        controllerEventSaved(event);
        failedAt = 0;
      } else {
        failedAt = millis() | 1;
      }
    }
    // Soon, not once a minute: an arrival stops others booking over it.
    static AbsenceRecord absence;
    static uint32_t absenceFailedAt = 0;
    if ((absenceFailedAt == 0 || millis() - absenceFailedAt >= RETRY_EVERY_MS) &&
        controllerNextAbsence(&absence)) {
      if (sendAbsence(absence)) {
        controllerAbsenceSaved(absence);
        absenceFailedAt = 0;
      } else {
        absenceFailedAt = millis() | 1;
      }
    }
  }

  if (alarmPhotoWaiting && photoTimer.due(RETRY_EVERY_MS / 2)) {
    if (sendPhoto(true)) alarmPhotoWaiting = false;
    photoTimer.done();
  }

  // Quicker in demo mode only; see DEMO_EVERY_MS.
  const bool fast = controllerSnapshot().demo;

  bool requestHandled = false;
  if (commandTimer.due(fast ? DEMO_EVERY_MS : COMMANDS_EVERY_MS)) {
    commandTimer.done();
    requestHandled = readCommands();
    if (requestHandled) delay(60);  // let the controller act before reporting
  }

  const Status s = controllerSnapshot();
  const bool changed = s.revision != sentRevision;
  if (requestHandled || liveTimer.due(fast ? DEMO_EVERY_MS : LIVE_EVERY_MS) ||
      (changed && liveTimer.due(fast ? DEMO_EVERY_MS : LIVE_SOONEST_MS))) {
    liveTimer.done();
    if (sendLive(s)) {
      sentRevision = s.revision;
      motionForLive = false;
    }
  }

  if (historyTimer.due(HISTORY_EVERY_MS)) {
    historyTimer.done();
    if (sendHistory(s)) motionForHistory = false;
  }

  static Timer healthTimer;
  if (healthTimer.due(fast ? DEMO_HEALTH_EVERY_MS : HISTORY_EVERY_MS)) {
    healthTimer.done();
    const uint8_t found = controllerProblems();
    for (int i = 0; i < lab::kProblems; i++) {
      if ((found & (1 << i)) == 0) continue;
      if (sendProblem(i)) controllerProblemSaved(i);
      break;  // one at a time is plenty
    }
    // Closed only once it was opened, so a short problem still leaves its
    // record behind.
    const uint8_t back = controllerRecoveries() & ~controllerProblems();
    for (int i = 0; i < lab::kProblems; i++) {
      if ((back & (1 << i)) == 0) continue;
      if (sendRecovery(i)) controllerRecoverySaved(i);
      break;
    }
  }

  if (photoTimer.due(PHOTO_EVERY_MS)) {
    photoTimer.done();
    sendPhoto(false);
  }

  const int32_t day = labDay(time(nullptr));
  // Not while an alarm is on: the uploads above matter more then.
  if ((scheduleTimer.due(SCHEDULE_EVERY_MS) || day != scheduleDay) &&
      s.safety != lab::SafetyState::Confirmed) {
    scheduleTimer.done();
    scheduleDay = day;
    readDevices();
    readWeek();
    readBookings(day);
    readSettings();
  }
}
