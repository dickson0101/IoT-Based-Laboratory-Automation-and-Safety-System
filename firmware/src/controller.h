// The part of the board that decides: sensors, safety, automation, outputs.
//
// It runs on its own task and never waits for the network. Everything else
// (the cloud, the OLED) reads a copy through controllerSnapshot() and asks for
// changes through the functions below.
#pragma once

#include <Arduino.h>

#include "lab_automation.h"
#include "lab_monitor.h"
#include "lab_safety.h"
#include "lab_text.h"

const int MAX_EVENTS = 12;
const int MAX_WEEK = 48;
// 14 opening hours, all booked as half hours.
const int MAX_BOOKINGS = 28;

struct Status {
  float temperature;  // NAN: the read failed
  float humidity;
  int smokeMv;
  bool motion;
  bool present;
  bool occupied;

  lab::SafetyState safety;
  uint8_t causes;
  bool warmingUp;
  bool fault;
  lab::GasLevel level;  // Low, Medium or High
  bool canCheck;        // a technician may close it
  bool canRaise;        // a technician may raise it to High
  char pausedBy[40];    // who closed it while the reading was still high
  char eventId[32];

  bool on[lab::kSlots];
  bool manual[lab::kSlots];
  // Seconds left of "keep on"; filled in by controllerSnapshot() only.
  uint32_t holdLeft[lab::kSlots];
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
// How the technician checked the room.
enum class CheckedHow : uint8_t { None, Camera, Person };

// An alarm as stored on the board until the cloud has it.
struct LabEvent {
  char id[32];  // empty: free place
  Category category;
  Stage stage;
  uint8_t causes;
  Outcome outcome;
  char checkedBy[40];
  CheckedHow how;          // how the technician checked
  bool high;               // reached High
  char raisedBy[40];       // the technician who raised it to High; empty: the board
  int32_t smokeMv;
  float temperature;
  uint32_t occurredAt, confirmedAt, clearedAt, closedAt;  // UTC seconds; 0: not yet
  bool demo;
  bool created;                                           // exists in the cloud
  bool dirty;                                             // the cloud is behind
  uint16_t revision;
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

// The highest readings since the last time this was asked, so a peak between
// two samples is not lost. NAN and -1: nothing measured since.
struct Peak {
  float temperature;
  int smokeMv;
};
Peak controllerTakePeak();

// What was measured in one second, kept for the history.
struct Second {
  uint32_t at;          // UTC seconds
  int16_t temperature;  // tenths of a degree; NO_READING: none
  int16_t humidity;     // percent; NO_READING: none
  int16_t smokeMv;      // NO_READING: the sensor is still warming up
  bool present;
};
const int16_t NO_READING = -32768;
const int SECONDS_KEPT = 180;
// Copies the seconds after `after`, oldest first; returns how many.
int controllerSecondsAfter(uint32_t after, Second out[SECONDS_KEPT]);

// False when refused.
bool requestSlot(int slot, bool manual, bool on, uint32_t holdSeconds = 0);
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
// A technician closes the alarm at any time. If the reading is still high
// the board keeps watching quietly and starts a new alarm if it gets worse.
bool requestRoomCheck(const char *eventId, Outcome outcome, const char *by, CheckedHow how);
// A technician found a real problem or fire: High at once.
bool requestRaiseHigh(const char *eventId, const char *by, CheckedHow how);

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

// True once after an alarm begins, so the camera takes a picture right away.
bool controllerTakePhotoRequest();

bool clockIsSet();
int32_t labDay(time_t utc);
int16_t labMinute(time_t utc);
void formatDay(int32_t day, char out[11]);  // "2026-11-22"
