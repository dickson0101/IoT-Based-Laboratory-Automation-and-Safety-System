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
bool closingAsked = false;  // the closing photo is wanted
uint32_t closingAskedAt = 0;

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

// The semester ("2026-09-01"), from the settings; empty: no dates set.
char semesterFrom[11] = "";
char semesterTo[11] = "";

// The record each problem last opened, so its recovery can close it.
String problemRecord[lab::kProblems];
// The problem whose record sendProblem() just made, for its email; -1: none.
int newProblem = -1;
bool newProblemDemo = false;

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
  // Only a record this call made is new: email about it once.
  if (code == 200) newProblem = problem, newProblemDemo = demo;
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

// Writes camera/{name}: the photo, its size and time, and [extra] (fields
// already in Firestore's typed form). Replaces the whole document.
bool putPhoto(const char *name, const Photo &photo, JsonObjectConst extra) {
  // By hand, so the photo is not copied into a JSON document as well.
  String more;
  if (!extra.isNull() && extra.size() > 0) {
    String json;
    serializeJson(extra, json);
    more = "," + json.substring(1, json.length() - 1);  // without the braces
  }
  String body;
  body.reserve(strlen(photo.base64) + more.length() + 320);
  body += "{\"fields\":{\"jpeg\":{\"bytesValue\":\"";
  body += photo.base64;
  body += "\"},\"width\":{\"integerValue\":\"" + String(photo.width) + "\"}";
  body += ",\"height\":{\"integerValue\":\"" + String(photo.height) + "\"}";
  body += ",\"capturedAt\":{\"timestampValue\":\"" + timestamp(photo.takenAt) + "\"}";
  body += more;
  body += "}}";
  String response;
  const int code = call("PATCH",  // The mask keeps the answer from carrying the whole photo back.
                        apiUrl(labPath() + "/camera/" + name) + "?mask.fieldPaths=width", body,
                        response);
  if (code != 200) Serial.printf("Photo upload failed (%d)\n", code);
  return code == 200;
}

// The latest photo; an alarm's photo is also kept on its own, with the
// alarm it belongs to, so the app can show it after newer photos.
bool sendPhoto(bool alarm) {
  Photo photo;
  if (!cameraTakePhoto(alarm, &photo)) return false;
  const bool saved = putPhoto("latest", photo, JsonObjectConst());
  if (alarm) {
    JsonDocument extra;
    putText(extra.to<JsonObject>(), "eventId", controllerSnapshot().eventId);
    putPhoto("alarm", photo, extra.as<JsonObjectConst>());
  }
  free(photo.base64);
  return saved;
}

// --- Alarm messages (item 14) -----------------------------------------------
//
// Sent by the board, so they arrive with the app closed. A confirmed smoke
// or heat alarm goes by email and WhatsApp; a sensor problem by email only.
// Each message is sent once per channel, tried at most NOTIFY_TRIES times;
// what the service answered is written back to the alarm, never more.
// Keys come from secrets.h and are never printed.

#if defined(EMAILJS_SERVICE_ID) && defined(EMAILJS_TEMPLATE_ID) && \
    defined(EMAILJS_PUBLIC_KEY) && defined(EMAILJS_PRIVATE_KEY)
#define HAVE_EMAILJS 1
#endif
#if defined(ULTRAMSG_INSTANCE) && defined(ULTRAMSG_TOKEN)
#define HAVE_ULTRAMSG 1
#endif

struct Recipients {
  bool emailOn, whatsappOn;
  int emailCount, phoneCount;
  char emails[NOTIFY_MAX_TO][64];
  char phones[NOTIFY_MAX_TO][20];
};
Recipients recipients = {};
char labName[40] = "the laboratory";

const uint8_t CH_EMAIL = 1, CH_WHATSAPP = 2;

struct Message {
  bool used;
  bool isEvent;  // an alarm: its result is written back
  char key[48];  // the alarm or health record it is about
  uint8_t pending, accepted, failed;
  uint8_t tries[2];
  uint16_t phonesDone;  // WhatsApp: who has it already (one bit each)
  uint32_t nextTryMs;
  bool waiting;  // nextTryMs is set
  char subject[80];
  char text[320];
};
const int OUTBOX = 6;
Message outbox[OUTBOX];
// What was queued already, so nothing is sent twice.
const int REMEMBERED = 16;
char queued[REMEMBERED][48];
int queuedNext = 0;

bool placeholder(const char *value) { return strncmp(value, "PUT_", 4) == 0; }

bool emailReady() {
#ifdef HAVE_EMAILJS
  return !placeholder(EMAILJS_SERVICE_ID) && !placeholder(EMAILJS_PRIVATE_KEY);
#else
  return false;
#endif
}

bool whatsappReady() {
#ifdef HAVE_ULTRAMSG
  return !placeholder(ULTRAMSG_INSTANCE) && !placeholder(ULTRAMSG_TOKEN);
#else
  return false;
#endif
}

// "instance123456" out of whatever was pasted (often the whole API address).
bool ultraMsgInstance(char out[24]) {
#ifdef HAVE_ULTRAMSG
  const char *at = strstr(ULTRAMSG_INSTANCE, "instance");
  if (at == nullptr) return false;
  int n = 0;
  for (const char *c = at; *c != '\0' && n < 23; c++) {
    const bool keep = (c - at) < 8 || (*c >= '0' && *c <= '9');
    if (!keep) break;
    out[n++] = *c;
  }
  out[n] = '\0';
  return n > 8;
#else
  (void)out;
  return false;
#endif
}

bool wasQueued(const char *key) {
  for (int i = 0; i < REMEMBERED; i++) {
    if (strcmp(queued[i], key) == 0) return true;
  }
  return false;
}

// "14:05 on 2026-11-27", in lab time.
void labWhen(time_t t, char out[24]) {
  char day[11];
  formatDay(labDay(t), day);
  const long minute = static_cast<long>(((t + LAB_UTC_OFFSET_S) % 86400) / 60);
  snprintf(out, 24, "%02ld:%02ld on %s", minute / 60, minute % 60, day);
}

bool queueMessage(const char *key, bool isEvent, uint8_t channels, const char *subject,
                  const char *text) {
  if (key[0] == '\0' || wasQueued(key)) return false;
  if (!(recipients.emailOn && recipients.emailCount > 0 && emailReady())) channels &= ~CH_EMAIL;
  if (!(recipients.whatsappOn && recipients.phoneCount > 0 && whatsappReady())) {
    channels &= ~CH_WHATSAPP;
  }
  copyText(queued[queuedNext], key, sizeof(queued[0]));
  queuedNext = (queuedNext + 1) % REMEMBERED;
  if (channels == 0) return false;
  int slot = -1;
  for (int i = 0; i < OUTBOX && slot < 0; i++) {
    if (!outbox[i].used) slot = i;
  }
  if (slot < 0) {
    Serial.println("Message not queued: the outbox is full");
    return false;
  }
  Message &m = outbox[slot];
  memset(&m, 0, sizeof(m));
  m.used = true;
  m.isEvent = isEvent;
  m.pending = channels;
  copyText(m.key, key, sizeof(m.key));
  copyText(m.subject, subject, sizeof(m.subject));
  copyText(m.text, text, sizeof(m.text));
  return true;
}

void countAlarm();  // the day's numbers, below

// A confirmed smoke or heat alarm, once, while it is recent.
void queueAlarm(const LabEvent &e) {
  if (e.confirmedAt == 0 || e.category == Category::Connectivity) return;
  // Each real alarm once in the day's numbers (demos are not counted).
  if (!e.demo && !wasQueued(e.id)) countAlarm();
  const time_t now = time(nullptr);
  if (now > static_cast<time_t>(e.occurredAt) &&
      now - static_cast<time_t>(e.occurredAt) > static_cast<time_t>(NOTIFY_MAX_AGE_S)) {
    return;
  }
  const bool heat = e.category == Category::Temperature;
  char when[24];
  labWhen(e.occurredAt, when);
  char subject[80], text[320];
  snprintf(subject, sizeof(subject), "%s%s: %s", e.demo ? "[Demo] " : "",
           heat ? "Too hot" : "Smoke alarm", labName);
  char temperature[24] = "unknown";
  if (!isnan(e.temperature)) snprintf(temperature, sizeof(temperature), "%.1f C", e.temperature);
  snprintf(text, sizeof(text),
           "%s%s in %s at %s (lab time). Smoke %ld mV, temperature %s. Open the Smart Lab "
           "app to see the photo and handle it.",
           e.demo ? "Demonstration only. " : "", heat ? "Too hot" : "Smoke alarm", labName, when,
           static_cast<long>(e.smokeMv), temperature);
  queueMessage(e.id, true, CH_EMAIL | CH_WHATSAPP, subject, text);
}

// A new sensor problem, by email only.
void queueProblem(const char *recordId, int problem, bool demo) {
  char when[24];
  labWhen(time(nullptr), when);
  char subject[80], text[320];
  snprintf(subject, sizeof(subject), "%sSensor problem: %s", demo ? "[Demo] " : "", labName);
  snprintf(text, sizeof(text),
           "%s%s needs a look in %s since %s (lab time): %s Open the Smart Lab app, Equipment "
           "health.",
           demo ? "Demonstration only. " : "", lab::problemSensor(problem), labName, when,
           demo ? lab::problemDemoNote(problem) : lab::problemNote(problem));
  queueMessage(recordId, false, CH_EMAIL, subject, text);
}

int postTo(const String &url, const String &body, const char *contentType, String &response) {
  WiFiClientSecure client;
  client.setInsecure();  // as for Firestore; noted in the report
  client.setHandshakeTimeout(8);
  HTTPClient http;
  http.setConnectTimeout(5000);
  http.setTimeout(10000);
  if (!http.begin(client, url)) return -1;
  http.addHeader("Content-Type", String(contentType));
  const int code = http.sendRequest("POST", body);
  response = code > 0 ? http.getString() : String();
  http.end();
  return code;
}

bool sendEmail(const Message &m) {
#ifdef HAVE_EMAILJS
  JsonDocument d;
  d["service_id"] = EMAILJS_SERVICE_ID;
  d["template_id"] = EMAILJS_TEMPLATE_ID;
  d["user_id"] = EMAILJS_PUBLIC_KEY;
  d["accessToken"] = EMAILJS_PRIVATE_KEY;
  JsonObject p = d["template_params"].to<JsonObject>();
  String to;
  for (int i = 0; i < recipients.emailCount; i++) {
    if (i > 0) to += ",";
    to += recipients.emails[i];
  }
  p["to_email"] = to;
  p["subject"] = m.subject;
  p["message"] = m.text;
  String body, response;
  serializeJson(d, body);
  const int code = postTo("https://api.emailjs.com/api/v1.0/email/send", body,
                          "application/json", response);
  if (code != 200) Serial.printf("Email not accepted (%d)\n", code);
  return code == 200;
#else
  (void)m;
  return false;
#endif
}

void formEncode(String &out, const char *text) {
  static const char *hex = "0123456789ABCDEF";
  for (const unsigned char *c = reinterpret_cast<const unsigned char *>(text); *c; c++) {
    if ((*c >= 'a' && *c <= 'z') || (*c >= 'A' && *c <= 'Z') || (*c >= '0' && *c <= '9') ||
        *c == '-' || *c == '_' || *c == '.' || *c == '~') {
      const char one[2] = {static_cast<char>(*c), '\0'};
      out += one;
    } else {
      const char three[4] = {'%', hex[*c >> 4], hex[*c & 15], '\0'};
      out += three;
    }
  }
}

// Each phone once; true when every phone has it.
bool sendWhatsApp(Message &m) {
#ifdef HAVE_ULTRAMSG
  char instance[24];
  if (!ultraMsgInstance(instance)) return false;
  const String url = String("https://api.ultramsg.com/") + instance + "/messages/chat";
  bool all = true;
  for (int i = 0; i < recipients.phoneCount; i++) {
    if (m.phonesDone & (1 << i)) continue;
    String body = "token=";
    formEncode(body, ULTRAMSG_TOKEN);
    body += "&to=";
    formEncode(body, recipients.phones[i]);
    body += "&body=";
    formEncode(body, m.text);
    String response;
    const int code = postTo(url, body, "application/x-www-form-urlencoded", response);
    const char *r = response.c_str();
    if (code == 200 && (strstr(r, "\"sent\":\"true\"") || strstr(r, "\"sent\":true"))) {
      m.phonesDone |= 1 << i;
    } else {
      all = false;
      Serial.printf("WhatsApp not accepted (%d)\n", code);
    }
  }
  return all;
#else
  (void)m;
  return false;
#endif
}

// What each channel's service answered, on the alarm.
bool recordResult(const Message &m) {
  Write w(labPath() + "/alerts/" + m.key);
  w.onlyIfThere();
  JsonArray mask = w.write["updateMask"]["fieldPaths"].to<JsonArray>();
  mask.add("notify");
  JsonObject n = w.fields["notify"]["mapValue"]["fields"].to<JsonObject>();
  if ((m.accepted | m.failed) & CH_EMAIL) {
    putText(n, "email", (m.accepted & CH_EMAIL) ? "accepted" : "failed");
  }
  if ((m.accepted | m.failed) & CH_WHATSAPP) {
    putText(n, "whatsapp", (m.accepted & CH_WHATSAPP) ? "accepted" : "failed");
  }
  return w.send() == 200;
}

// One channel of one message per call, so the loop is never held up long.
void serviceOutbox() {
  for (int i = 0; i < OUTBOX; i++) {
    Message &m = outbox[i];
    if (!m.used || m.pending == 0) continue;
    if (m.waiting && static_cast<int32_t>(millis() - m.nextTryMs) < 0) continue;
    const uint8_t ch = (m.pending & CH_EMAIL) ? CH_EMAIL : CH_WHATSAPP;
    const int index = ch == CH_EMAIL ? 0 : 1;
    const bool ok = ch == CH_EMAIL ? sendEmail(m) : sendWhatsApp(m);
    m.tries[index]++;
    if (ok) {
      m.pending &= ~ch;
      m.accepted |= ch;
      m.waiting = false;
    } else if (m.tries[index] >= NOTIFY_TRIES) {
      m.pending &= ~ch;
      m.failed |= ch;
      m.waiting = false;
    } else {
      m.waiting = true;
      m.nextTryMs = millis() + NOTIFY_RETRY_MS;
    }
    if (m.pending == 0) {
      // Kept until the alarm has the result; an alarm deleted by hand is let go.
      if (!m.isEvent || recordResult(m)) m.used = false;
    }
    return;
  }
  // Results still to be written (the write failed before).
  for (int i = 0; i < OUTBOX; i++) {
    Message &m = outbox[i];
    if (m.used && m.pending == 0 && recordResult(m)) m.used = false;
  }
}

// Who receives the messages: labs/{lab}/private/notify, set in the app by an
// administrator. Missing: nobody.
void readRecipients() {
  JsonDocument doc;
  int code = 0;
  if (!getJson("GET", apiUrl(labPath() + "/private/notify"), "", doc, &code)) {
    if (code == 404) recipients = {};
    return;
  }
  Recipients r = {};
  JsonObjectConst f = doc["fields"];
  r.emailOn = f["emailOn"]["booleanValue"] | false;
  r.whatsappOn = f["whatsappOn"]["booleanValue"] | false;
  for (JsonVariantConst v : f["emails"]["arrayValue"]["values"].as<JsonArrayConst>()) {
    const char *e = v["stringValue"] | "";
    if (r.emailCount < NOTIFY_MAX_TO && strchr(e, '@') != nullptr) {
      copyText(r.emails[r.emailCount++], e, sizeof(r.emails[0]));
    }
  }
  for (JsonVariantConst v : f["phones"]["arrayValue"]["values"].as<JsonArrayConst>()) {
    const char *p = v["stringValue"] | "";
    if (r.phoneCount < NOTIFY_MAX_TO && strlen(p) >= 8) {
      copyText(r.phones[r.phoneCount++], p, sizeof(r.phones[0]));
    }
  }
  recipients = r;
}

// --- The day in numbers (dailyStats/{date}) ---------------------------------
//
// Once a minute the board adds what it measures to that day's totals; every
// ten minutes it sends only what is new, as increments (and highest and
// lowest), so a restart loses nothing already sent, and two sends never
// count twice. Offline, the totals wait. The app's Report reads one small
// document a day: a year is 365 reads.

struct DayStats {
  int32_t day;  // -1: nothing waiting
  uint16_t minutes, occupied, lights, cooling, tempN, humN, luxN;
  float tempSum, tempMax, tempMin, humSum, luxSum;
  int32_t smokeMax;
  uint8_t alarms;
};
DayStats dayWaiting = {-1};
DayStats dayCarried = {-1};  // yesterday's, not sent before midnight

void resetStats(DayStats &d, int32_t day) {
  memset(&d, 0, sizeof(d));
  d.day = day;
  d.tempMax = -1000;
  d.tempMin = 1000;
  d.smokeMax = -1;
}

DayStats &statsFor(int32_t day) {
  if (dayWaiting.day != day) {
    if (dayWaiting.day >= 0 && dayWaiting.minutes + dayWaiting.alarms > 0) {
      dayCarried = dayWaiting;  // sent at the next chance
    }
    resetStats(dayWaiting, day);
  }
  return dayWaiting;
}

void sampleDay(const Status &s) {
  if (!clockIsSet()) return;
  DayStats &d = statsFor(labDay(time(nullptr)));
  d.minutes++;
  if (s.occupied) d.occupied++;
  bool light = false, cool = false;
  for (int i = 0; i < lab::kSlots; i++) {
    if (!s.on[i]) continue;
    if (s.kind[i] == lab::Kind::Light) light = true;
    if (s.kind[i] == lab::Kind::Cooling) cool = true;
  }
  if (light) d.lights++;
  if (cool) d.cooling++;
  if (!isnan(s.temperature)) {
    d.tempSum += s.temperature;
    d.tempN++;
    if (s.temperature > d.tempMax) d.tempMax = s.temperature;
    if (s.temperature < d.tempMin) d.tempMin = s.temperature;
  }
  if (!isnan(s.humidity)) {
    d.humSum += s.humidity;
    d.humN++;
  }
  if (s.lux >= 0) {
    d.luxSum += s.lux;
    d.luxN++;
  }
  if (s.smokeMv > d.smokeMax) d.smokeMax = s.smokeMv;
}

void countAlarm() {
  if (clockIsSet()) statsFor(labDay(time(nullptr))).alarms++;
}

bool sendDay(const DayStats &d) {
  char date[11];
  formatDay(d.day, date);
  Write w(labPath() + "/dailyStats/" + date);
  putText(w.fields, "date", date);
  // Only the date is written as is; everything else adds to what is there.
  JsonArray mask = w.write["updateMask"]["fieldPaths"].to<JsonArray>();
  mask.add("date");
  JsonArray t = w.write["updateTransforms"].to<JsonArray>();
  auto add = [&](const char *field, long value) {
    if (value == 0) return;
    JsonObject x = t.add<JsonObject>();
    x["fieldPath"] = field;
    x["increment"]["integerValue"] = String(value);
  };
  auto addReal = [&](const char *field, float value) {
    if (value == 0) return;
    JsonObject x = t.add<JsonObject>();
    x["fieldPath"] = field;
    x["increment"]["doubleValue"] = value;
  };
  auto most = [&](const char *field, const char *how, float value) {
    JsonObject x = t.add<JsonObject>();
    x["fieldPath"] = field;
    x[how]["doubleValue"] = value;
  };
  add("minutes", d.minutes);
  add("occupiedMinutes", d.occupied);
  add("lightMinutes", d.lights);
  add("coolingMinutes", d.cooling);
  add("alarms", d.alarms);
  add("tempCount", d.tempN);
  addReal("tempSum", d.tempSum);
  add("humidityCount", d.humN);
  addReal("humiditySum", d.humSum);
  add("lightCount", d.luxN);
  addReal("lightSum", d.luxSum);
  if (d.tempN > 0) {
    most("tempMax", "maximum", d.tempMax);
    most("tempMin", "minimum", d.tempMin);
  }
  if (d.smokeMax >= 0) most("smokeMax", "maximum", static_cast<float>(d.smokeMax));
  // Not w.serverTime(): it starts the list again and would drop the above.
  JsonObject at = t.add<JsonObject>();
  at["fieldPath"] = "updatedAt";
  at["setToServerValue"] = "REQUEST_TIME";
  return w.send() == 200;
}

// Yesterday's first, then today's so far.
void flushDays() {
  if (dayCarried.day >= 0) {
    if (!sendDay(dayCarried)) return;
    dayCarried.day = -1;
  }
  if (dayWaiting.day >= 0 && dayWaiting.minutes + dayWaiting.alarms > 0) {
    if (sendDay(dayWaiting)) resetStats(dayWaiting, dayWaiting.day);
  }
}

// --- AI: the closing check (A5) --------------------------------------------

bool groqConfigured() {
#ifdef GROQ_API_KEY
  return strncmp(GROQ_API_KEY, "PUT_", 4) != 0;
#else
  return false;
#endif
}

// One photo and a question for Groq's vision model. The answer's text, or
// false. Only words come back: nothing here can change what the board does.
bool askVision(const char *prompt, const char *base64Jpeg, String &answer) {
#ifdef GROQ_API_KEY
  JsonDocument text;
  text.set(prompt);
  String quoted;  // the prompt as a JSON string, escaped
  serializeJson(text, quoted);
  // By hand, so the photo is not copied into a JSON document as well.
  String body;
  body.reserve(strlen(base64Jpeg) + quoted.length() + 400);
  body += "{\"model\":\"";
  body += GROQ_VISION_MODEL;
  body += "\",\"temperature\":0,\"max_completion_tokens\":700,";
  body += "\"response_format\":{\"type\":\"json_object\"},";
  body += "\"messages\":[{\"role\":\"user\",\"content\":[{\"type\":\"text\",\"text\":";
  body += quoted;
  body += "},{\"type\":\"image_url\",\"image_url\":{\"url\":\"data:image/jpeg;base64,";
  body += base64Jpeg;
  body += "\"}}]}]}";

  WiFiClientSecure client;
  client.setInsecure();  // as for Firestore; noted in the report
  client.setHandshakeTimeout(8);
  HTTPClient http;
  http.setConnectTimeout(5000);
  http.setTimeout(VISION_TIMEOUT_MS);
  if (!http.begin(client, "https://api.groq.com/openai/v1/chat/completions")) return false;
  http.addHeader("Content-Type", "application/json");
  http.addHeader("Authorization", String("Bearer ") + GROQ_API_KEY);
  const int code = http.sendRequest("POST", body);
  const String response = code > 0 ? http.getString() : String();
  http.end();
  if (code != 200) {
    Serial.printf("AI did not answer (%d)\n", code);
    return false;
  }
  JsonDocument doc;
  if (deserializeJson(doc, response)) return false;
  const char *content = doc["choices"][0]["message"]["content"] | "";
  if (content[0] == '\0') return false;
  answer = content;
  return true;
#else
  (void)prompt;
  (void)base64Jpeg;
  (void)answer;
  return false;
#endif
}

const char *const CLOSING_PROMPT =
    "This photo is from a fixed camera in a university teaching laboratory, taken at closing "
    "time after the last class, with nobody in the room. List only things you can clearly see "
    "that should not be left like this overnight: tools or equipment left out (soldering "
    "irons, power supplies, hot plates, multimeters, laptops, chargers), anything that looks "
    "switched on (lit displays, indicator lights, glowing parts), open containers or spills, "
    "bags or personal items. Never guess about what you cannot see. Answer with JSON only: "
    "{\"items\":[{\"what\":\"soldering iron\",\"where\":\"on the bench, left\","
    "\"why\":\"left out, may still be hot\"}]}. Use an empty list when nothing needs "
    "attention. At most 5 items, in English.";
const int MAX_FINDINGS = 5;

// "Soldering iron (bench, left)".
void findingName(const char *what, const char *where, char out[64]) {
  if (where[0] != '\0') {
    snprintf(out, 64, "%s (%s)", what, where);
  } else {
    snprintf(out, 64, "%s", what);
  }
  if (out[0] >= 'a' && out[0] <= 'z') out[0] = out[0] - 'a' + 'A';
}

// One thing the closing check saw, as an equipment-health record for staff
// to look at and mark fixed. One record per thing per day; in demo mode one
// per run, marked as a demonstration.
bool sendFinding(int index, const char *what, const char *where, const char *why, bool demo) {
  const time_t now = time(nullptr);
  char day[11];
  formatDay(labDay(now), day);
  char id[48];
  if (demo) {
    const long minute = static_cast<long>(((now + LAB_UTC_OFFSET_S) % 86400) / 60);
    snprintf(id, sizeof(id), "demo-ai-close-%s-%02ld%02ld-%d", day, minute / 60, minute % 60,
             index);
  } else {
    snprintf(id, sizeof(id), "ai-close-%s-%d", day, index);
  }
  char location[64];
  findingName(what, where, location);
  char note[300];
  snprintf(note, sizeof(note), "%sClosing check (AI): %s. Check it, then mark it fixed.",
           demo ? "Demo: " : "", why[0] != '\0' ? why : "seen in the closing photo");
  Write w(labPath() + "/health/" + id);
  w.onlyIfNew();
  putText(w.fields, "source", "system");
  putText(w.fields, "location", location);
  putText(w.fields, "note", note);
  putText(w.fields, "status", "open");
  if (demo) putBool(w.fields, "demo", true);
  w.serverTime("createdAt");
  const int code = w.send();
  return code == 200 || code == 409;
}

// The photo (with the lights held on), the question, the records. Gives the
// lights back as soon as the photo is taken.
void closingCheck() {
  Photo photo;
  const bool took = cameraTakePhoto(true, &photo);
  controllerClosingPhotoTaken();
  if (!took) {
    Serial.println("Closing check: no photo");
    return;
  }
  const bool demo = controllerSnapshot().demo;
  // What the app shows on the Camera page: this photo and what came of it.
  JsonDocument result;
  JsonObject fields = result.to<JsonObject>();
  JsonArray names = fields["items"]["arrayValue"]["values"].to<JsonArray>();
  if (demo) putBool(fields, "demo", true);

  String answer;
  JsonDocument doc;
  const bool asked = askVision(CLOSING_PROMPT, photo.base64, answer);
  if (!asked) {
    Serial.println("Closing check: AI unavailable");
    putText(fields, "result", "unavailable");
  } else if (deserializeJson(doc, answer)) {
    Serial.println("Closing check: the AI answer could not be read");
    putText(fields, "result", "unavailable");
  } else {
    int found = 0;
    for (JsonObjectConst item : doc["items"].as<JsonArrayConst>()) {
      if (found >= MAX_FINDINGS) break;
      const char *what = item["what"] | "";
      if (what[0] == '\0') continue;
      const char *where = item["where"] | "";
      sendFinding(found++, what, where, item["why"] | "", demo);
      char name[64];
      findingName(what, where, name);
      names.add<JsonObject>()["stringValue"] = name;
    }
    putText(fields, "result", found > 0 ? "found" : "clear");
    Serial.printf("Closing check: %d thing(s) to look at\n", found);
  }
  putPhoto("closing", photo, result.as<JsonObjectConst>());
  free(photo.base64);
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
      // The course code is shorter, so it fits the OLED; else the subject.
      const char *code = getText(f["code"]);
      copyText(entry.session.title, code[0] != '\0' ? code : getText(f["subject"]),
               sizeof(entry.session.title));
      entry.session.start = static_cast<int16_t>(start);
      entry.session.end = static_cast<int16_t>(end);
    }
  } else if (code != 404) {
    return;  // keep the saved copy
  }
  // Outside the semester the weekly classes do not happen.
  char today[11];
  formatDay(labDay(time(nullptr)), today);
  if ((semesterFrom[0] != '\0' && strcmp(today, semesterFrom) < 0) ||
      (semesterTo[0] != '\0' && strcmp(today, semesterTo) > 0)) {
    count = 0;
  }
  controllerSetWeek(week, count);
}

// timetable/cancel-{date}: the classes cancelled on that day.
void readCancelled(int32_t day) {
  char date[11];
  formatDay(day, date);
  JsonDocument doc;
  int code = 0;
  static char ids[MAX_CANCELLED][32];
  memset(ids, 0, sizeof(ids));
  int count = 0;
  if (getJson("GET", apiUrl(labPath() + "/timetable/cancel-" + date), "", doc, &code)) {
    for (JsonVariantConst v : doc["fields"]["ids"]["arrayValue"]["values"].as<JsonArrayConst>()) {
      if (count >= MAX_CANCELLED) break;
      copyText(ids[count++], v["stringValue"] | "", sizeof(ids[0]));
    }
  } else if (code != 404) {
    return;  // keep what it had
  }
  controllerSetCancelled(day, ids, count);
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
    copyText(semesterFrom, f["semesterFrom"]["stringValue"] | "", sizeof(semesterFrom));
    copyText(semesterTo, f["semesterTo"]["stringValue"] | "", sizeof(semesterTo));
    const char *name = f["name"]["stringValue"] | "";
    if (name[0] != '\0') copyText(labName, name, sizeof(labName));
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
  // The day's numbers are kept whether or not the board is online.
  static Timer sampleTimer;
  if (sampleTimer.due(HISTORY_EVERY_MS)) {
    sampleTimer.done();
    sampleDay(controllerSnapshot());
  }
  if (controllerClosingPhotoRequest()) {
    closingAsked = true;
    closingAskedAt = millis();
  }
  // Offline too long: the lights would be off again, so no photo today.
  if (closingAsked && millis() - closingAskedAt > CLOSING_SETTLE_MS + 12000) {
    closingAsked = false;
    controllerClosingPhotoTaken();
    Serial.println("Closing check skipped: no connection");
  }
  if (WiFi.status() != WL_CONNECTED || !configured() || !clockIsSet() || !signIn()) return;

  if (uploadTimer.due(1000)) {
    uploadTimer.done();
    static LabEvent event;
    static uint32_t failedAt = 0;
    if ((failedAt == 0 || millis() - failedAt >= RETRY_EVERY_MS) && controllerNextEvent(&event)) {
      if (sendEvent(event)) {
        controllerEventSaved(event);
        queueAlarm(event);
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

  serviceOutbox();

  if (alarmPhotoWaiting && photoTimer.due(RETRY_EVERY_MS / 2)) {
    if (sendPhoto(true)) alarmPhotoWaiting = false;
    photoTimer.done();
  }

  if (closingAsked && millis() - closingAskedAt >= CLOSING_SETTLE_MS) {
    closingAsked = false;
    if (groqConfigured()) {
      closingCheck();
    } else {
      controllerClosingPhotoTaken();
      Serial.println("Closing check skipped: no Groq key in secrets.h");
    }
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

  static Timer dayTimer;
  if (dayTimer.due(DAY_STATS_EVERY_MS) || dayCarried.day >= 0) {
    dayTimer.done();
    flushDays();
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
      if (newProblem >= 0) {
        queueProblem(problemRecord[newProblem].c_str(), newProblem, newProblemDemo);
        newProblem = -1;
      }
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
    readSettings();  // first: the semester decides which classes count
    readWeek();
    readCancelled(day);
    readBookings(day);
    readRecipients();
  }
}
