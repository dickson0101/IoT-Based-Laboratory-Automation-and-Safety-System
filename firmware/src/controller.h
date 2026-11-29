// The part of the board that decides: sensors, safety, automation, outputs.
//
// It runs on its own task and never waits for the network. Everything else
// (the cloud, the OLED) reads a copy through controllerSnapshot() and asks for
// changes through the functions below.
#pragma once

#include <Arduino.h>

#include "lab_automation.h"
#include "lab_closing.h"
#include "lab_monitor.h"
#include "lab_safety.h"
#include "lab_text.h"

const int MAX_EVENTS = 12;
// A late booking needs two: not arrived, then arrived.
const int MAX_ABSENCES = 10;
const int MAX_WEEK = 48;
// 14 opening hours, all booked as half hours.
const int MAX_BOOKINGS = 28;

struct Status {
  float temperature;  // NAN: the read failed
  float humidity;
  float lux;  // negative: the read failed
  int smokeMv;
  bool motion;
  bool present;
  bool occupied;

  lab::SafetyState safety;
  uint8_t causes;
  bool warmingUp;
  bool fault;
  bool canCheck;
  char eventId[32];

  bool on[lab::kSlots];
  bool manual[lab::kSlots];
  lab::Kind kind[lab::kSlots];
  lab::Reason reason[lab::kSlots];
  char names[lab::kSlots][16];

  char scheduleLine[lab::kOledColumns + 1];
  bool demo;
  uint32_t demoSecondsLeft;
  int16_t demoMinute;  // the pretended time of day; -1: the real one
  // Grows whenever something changed that the app should hear about at once.
  uint32_t revision;
};

enum class Stage : uint8_t { Suspected, Confirmed, Clear, Dismissed, Checked, Fault, Recovered };
enum class Category : uint8_t { Safety, Temperature, Connectivity };
enum class Outcome : uint8_t { None, Real, False, Test };

// An alarm as stored on the board until the cloud has it.
struct LabEvent {
  char id[32];  // empty: free place
  Category category;
  Stage stage;
  uint8_t causes;
  Outcome outcome;
  char checkedBy[40];
  int32_t smokeMv;
  float temperature;
  uint32_t occurredAt, confirmedAt, clearedAt, closedAt;  // UTC seconds; 0: not yet
  bool demo;
  bool created;                                           // exists in the cloud
  bool dirty;                                             // the cloud is behind
  uint16_t revision;
};

struct AbsenceRecord {
  bool used;
  bool demo;
  bool arrived;
  int32_t day;  // days since 1970, UTC+8
  lab::Session session;
};

struct WeekEntry {
  uint8_t day;  // 0 = Monday
  lab::Session session;
};

struct DeviceInfo {
  lab::Kind kind;
  char name[16];
};

// Sets every output to a known level. The first thing the board does.
void outputsBegin();
void controllerBegin();

Status controllerSnapshot();

// False when refused.
bool requestSlot(int slot, bool manual, bool on);
void requestAllAutomatic();
// `minute`: pretend it is this time of day, or -1 for the real time.
bool requestDemo(bool on, int16_t minute);
// Sensor problems waiting to be reported, one bit each (lab::Problem).
uint8_t controllerProblems();
void controllerProblemSaved(int problem);
// Problems that ended: the board marks their record recovered.
uint8_t controllerRecoveries();
void controllerRecoverySaved(int problem);
void requestCycleLights();
bool requestToggleCooling();
bool requestRoomCheck(const char *eventId, Outcome outcome, const char *by);

void controllerSetDevices(const DeviceInfo devices[lab::kSlots]);
void controllerSetSettings(const lab::AutomationSettings &settings);
void controllerSetWeek(const WeekEntry *entries, int count);
// Classes cancelled on one day (their timetable ids): left out of that day
// only, so no early cooling and no "nobody came" for them.
const int MAX_CANCELLED = 8;
void controllerSetCancelled(int32_t day, const char ids[][32], int count);
void controllerSetBookings(int32_t day, const lab::Session *bookings, int count);

// The next thing waiting to be uploaded, and the receipt once it is.
bool controllerNextEvent(LabEvent *out);
void controllerEventSaved(const LabEvent &sent);
bool controllerNextAbsence(AbsenceRecord *out);
void controllerAbsenceSaved(const AbsenceRecord &sent);

// True once after an alarm begins, so the camera takes a picture right away.
bool controllerTakePhotoRequest();
// A5: true once a day, when the closing photo should be taken. The lights
// are held on until controllerClosingPhotoTaken() or 20 seconds.
bool controllerClosingPhotoRequest();
void controllerClosingPhotoTaken();
void controllerSetLux(float lux);

bool clockIsSet();
int32_t labDay(time_t utc);
int16_t labMinute(time_t utc);
void formatDay(int32_t day, char out[11]);  // "2026-11-22"
