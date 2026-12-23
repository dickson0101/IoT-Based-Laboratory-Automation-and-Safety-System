// Who decides each output (spec v2.1, section 2). First match wins:
//   1 safety  2 manual  3 no-show  4 class or booking  5 someone in  6 empty
//
// A class or booking gets the cooling ready by itself. Lights wait for a
// person (O4): they come on when someone is in, and once the class has
// arrived they stay on until it ends.
//
// Cooling follows classes and bookings only (decided 2026-11-27): someone in
// with nothing booked switches the lights on, not the cooling. In the demo box
// a running fan also looks like a person to the radar, so this keeps it from
// holding itself on.
//
// Radar zones are not in yet (they need the UART wire and measured distances),
// so "someone in" switches every light on.
#pragma once

#include <stdint.h>
#include <string.h>

#include "lab_schedule.h"

namespace lab {

const int kSlots = 5;
// Output slots of the three named lights, counting from 0.
const int kMainLight = 0;
const int kFrontLight = 1;

enum class Kind : uint8_t { None, Light, Cooling };

enum class Reason : uint8_t {
  Unused,
  Safety,
  Manual,
  NoShow,
  Timetable,
  Occupancy,
  Vacancy,
  Waiting,
  NoClass,
};

inline const char *reasonName(Reason r) {
  switch (r) {
    case Reason::Safety: return "safety";
    case Reason::Manual: return "manual";
    case Reason::NoShow: return "noShow";
    case Reason::Timetable: return "timetable";
    case Reason::Occupancy: return "occupancy";
    case Reason::Vacancy: return "vacancy";
    case Reason::Waiting: return "waiting";
    case Reason::NoClass: return "noClass";
    default: return "unused";
  }
}

struct AutomationSettings {
  uint16_t vacancyMinutes;
  uint16_t preparationMinutes;
  uint16_t noShowMinutes;
  // Read from the same document; used by Safety, not by automation.
  int16_t smokeAlarmMv;
  int16_t heatAlarmC;
  // No longer used (2026-12-22); kept so what the board has stored still fits.
  int16_t gasRiseMv;
};

inline AutomationSettings defaultSettings() {
  AutomationSettings s;
  s.vacancyMinutes = 15;
  s.preparationMinutes = 15;
  s.noShowMinutes = 15;
  s.smokeAlarmMv = 1200;
  s.heatAlarmC = 45;
  s.gasRiseMv = 250;
  return s;
}

struct AutomationInput {
  uint32_t nowSeconds;  // since start-up; never jumps
  int32_t day;          // days since 1970 in UTC+8
  int16_t minute;       // after midnight in UTC+8; -1 while the clock is unset
  bool occupied;
  bool alarm;
  const Session *sessions;
  int sessionCount;
  // Demo mode only: the 15-minute waits of automation become this many
  // seconds. 0 in normal use.
  uint32_t waitSeconds;
  // Demo mode only: how long the room must be empty before the lights go
  // off, in seconds (shorter, so it shows at once). 0: as waitSeconds.
  uint32_t vacancySeconds;
};

// Who came, for the cloud.
//   A class: nobody came in its first 15 minutes, which is final.
//   A booking (O6): the same, but a later arrival is reported as well
//   (`arrived`). That makes it Late; without one it becomes a No-show.
struct Absence {
  bool happened;
  bool arrived;
  Session session;
};

class Automation {
 public:
  Automation() : settings_(defaultSettings()), emptySince_(0), started_(false), alarm_(false), lastWait_(0) {
    for (int i = 0; i < kSlots; i++) {
      kinds_[i] = i < 3 ? Kind::Light : (i == 3 ? Kind::Cooling : Kind::None);
      on_[i] = false;
      manual_[i] = false;
      manualSince_[i] = 0;
      holdUntil_[i] = 0;
      reasons_[i] = Reason::Unused;
    }
    memset(&watch_, 0, sizeof(watch_));
  }

  void setSettings(const AutomationSettings &s) { settings_ = s; }
  const AutomationSettings &settings() const { return settings_; }

  void setKind(int slot, Kind kind) {
    if (!valid(slot) || kinds_[slot] == kind) return;
    kinds_[slot] = kind;
    manual_[slot] = false;
    holdUntil_[slot] = 0;
    if (kind == Kind::None || (alarm_ && kind != Kind::Light)) on_[slot] = false;
  }

  // False when refused: cooling cannot be switched on during an alarm.
  // [holdSeconds] keeps it as set that long even in an empty room (someone
  // working still, whom the sensors stop seeing); 0 is the usual 15 minutes.
  bool setManual(int slot, bool on, uint32_t nowSeconds, uint32_t holdSeconds = 0) {
    if (!valid(slot) || kinds_[slot] == Kind::None) return false;
    if (alarm_ && on && kinds_[slot] != Kind::Light) return false;
    on_[slot] = on;
    manual_[slot] = true;
    manualSince_[slot] = nowSeconds;
    holdUntil_[slot] = holdSeconds == 0 ? 0 : nowSeconds + holdSeconds;
    reasons_[slot] = Reason::Manual;
    return true;
  }

  void setAutomatic(int slot) {
    if (!valid(slot)) return;
    manual_[slot] = false;
    holdUntil_[slot] = 0;
  }
  void allAutomatic() {
    for (int i = 0; i < kSlots; i++) {
      manual_[i] = false;
      holdUntil_[i] = 0;
    }
  }

  // Seconds left of a hold, or 0.
  uint32_t holdLeft(int slot, uint32_t nowSeconds) const {
    if (!valid(slot) || !manual_[slot] || holdUntil_[slot] == 0) return 0;
    return holdUntil_[slot] > nowSeconds ? holdUntil_[slot] - nowSeconds : 0;
  }

  // Called the moment an alarm starts or ends, before the next tick.
  void setAlarm(bool alarm) {
    alarm_ = alarm;
    if (!alarm) return;
    for (int i = 0; i < kSlots; i++) {
      if (kinds_[i] == Kind::Light) continue;  // lights stay as they are
      on_[i] = false;
      manual_[i] = false;
      holdUntil_[i] = 0;
      if (kinds_[i] != Kind::None) reasons_[i] = Reason::Safety;
    }
  }

  // Button 4: all on -> front -> front + main -> off.
  void cycleLights(uint32_t now) {
    bool all = true, front = true, frontMain = true;
    for (int i = 0; i < kSlots; i++) {
      if (kinds_[i] != Kind::Light) continue;
      all = all && on_[i];
      front = front && on_[i] == (i == kFrontLight);
      frontMain = frontMain && on_[i] == (i == kFrontLight || i == kMainLight);
    }
    for (int i = 0; i < kSlots; i++) {
      if (kinds_[i] != Kind::Light) continue;
      bool next;
      if (all) {
        next = i == kFrontLight;
      } else if (front) {
        next = i == kFrontLight || i == kMainLight;
      } else if (frontMain) {
        next = false;
      } else {
        next = true;
      }
      setManual(i, next, now);
    }
  }

  // Button 2. False when refused.
  bool toggleCooling(uint32_t now) {
    bool anyOn = false, accepted = false;
    for (int i = 0; i < kSlots; i++) anyOn = anyOn || (kinds_[i] == Kind::Cooling && on_[i]);
    for (int i = 0; i < kSlots; i++) {
      if (kinds_[i] == Kind::Cooling && setManual(i, !anyOn, now)) accepted = true;
    }
    return accepted;
  }

  Absence tick(const AutomationInput &in) {
    Absence absence;
    memset(&absence, 0, sizeof(absence));
    const uint32_t now = in.nowSeconds;
    if (!started_) {
      started_ = true;
      emptySince_ = now;
    }
    if (in.occupied) emptySince_ = now;
    if (in.alarm != alarm_) setAlarm(in.alarm);

    const uint32_t emptyFor = now - emptySince_;
    const uint32_t vacancy = in.vacancySeconds ? in.vacancySeconds
                             : in.waitSeconds  ? in.waitSeconds
                                               : settings_.vacancyMinutes * 60u;
    if (in.waitSeconds != lastWait_) {
      lastWait_ = in.waitSeconds;
      memset(&watch_, 0, sizeof(watch_));
    }
    const bool clock = in.minute >= 0;
    const Session *current = clock ? sessionNow(in.sessions, in.sessionCount, in.minute) : nullptr;
    const Session *next = clock ? sessionNext(in.sessions, in.sessionCount, in.minute) : nullptr;
    const bool preparing = next != nullptr && next->start - in.minute <= settings_.preparationMinutes;

    bool noShow = false;
    if (current != nullptr) {
      if (!watch_.active || watch_.day != in.day || strcmp(watch_.id, current->id) != 0) {
        memset(&watch_, 0, sizeof(watch_));
        watch_.active = true;
        watch_.day = in.day;
        strncpy(watch_.id, current->id, sizeof(watch_.id) - 1);
        watch_.from = in.minute;
        watch_.fromSeconds = now;
      }
      if (in.occupied && !watch_.arrived) {
        watch_.arrived = true;
        // Counted from the booking's own start, so an arrival after a restart
        // is still reported. Without a "not arrived" before it, it means nothing.
        const bool late = in.waitSeconds ? now - watch_.fromSeconds >= in.waitSeconds
                                         : in.minute - current->start >= settings_.noShowMinutes;
        if (current->booking && late) {
          absence.happened = true;
          absence.arrived = true;
          absence.session = *current;
        }
      }
      // After a restart mid-class, wait the whole time again before deciding.
      const int from = watch_.from > current->start ? watch_.from : current->start;
      const bool waited = in.waitSeconds ? now - watch_.fromSeconds >= in.waitSeconds
                                         : in.minute - from >= settings_.noShowMinutes;
      noShow = !watch_.arrived && waited;
      if (noShow && !watch_.recorded) {
        watch_.recorded = true;
        // Absence is only recorded when the board saw the start of the class.
        if (watch_.from <= current->start + 1) {
          absence.happened = true;
          absence.session = *current;
        }
      }
    }
    // A class or booking lets go once everyone has been out for the usual
    // wait, and takes the room back when someone returns (classes too since
    // 2026-12-22; they used to keep it on to their end).
    const bool left = current != nullptr && watch_.arrived && emptyFor >= vacancy;
    const bool classOn = (current != nullptr && !noShow && !left) || preparing;
    const bool attended = in.occupied || (current != nullptr && watch_.arrived && !left);

    for (int i = 0; i < kSlots; i++) {
      if (kinds_[i] == Kind::None) {
        on_[i] = false;
        reasons_[i] = Reason::Unused;
        continue;
      }
      if (alarm_ && kinds_[i] != Kind::Light) {
        on_[i] = false;
        reasons_[i] = Reason::Safety;
        continue;
      }
      if (manual_[i] && holdUntil_[i] != 0) {
        if (now < holdUntil_[i]) {
          reasons_[i] = Reason::Manual;
          continue;
        }
        // The hold is over: from now, the usual wait in an empty room.
        manualSince_[i] = holdUntil_[i];
        holdUntil_[i] = 0;
      }
      if (manual_[i]) {
        const uint32_t pressed = now - manualSince_[i];
        const uint32_t quiet = pressed < emptyFor ? pressed : emptyFor;
        // During an alarm a person's choice of lights stands.
        if (alarm_ || quiet < vacancy) {
          reasons_[i] = Reason::Manual;
          continue;
        }
        manual_[i] = false;
      }
      if (alarm_) {
        reasons_[i] = Reason::Safety;  // automatic changes wait
      } else if (classOn && (kinds_[i] != Kind::Light || attended)) {
        on_[i] = true;
        reasons_[i] = Reason::Timetable;
      } else if (noShow) {
        on_[i] = false;
        reasons_[i] = Reason::NoShow;
      } else if (kinds_[i] != Kind::Light) {
        on_[i] = false;
        // A class or booking everyone left counts as an empty room.
        reasons_[i] = current != nullptr ? Reason::Vacancy : Reason::NoClass;
      } else if (in.occupied) {
        on_[i] = true;
        reasons_[i] = Reason::Occupancy;
      } else if (emptyFor >= vacancy) {
        on_[i] = false;
        reasons_[i] = Reason::Vacancy;
      } else {
        reasons_[i] = on_[i] ? Reason::Waiting : Reason::Vacancy;
      }
    }
    return absence;
  }

  bool on(int slot) const { return valid(slot) && on_[slot]; }
  bool manual(int slot) const { return valid(slot) && manual_[slot]; }
  Kind kind(int slot) const { return valid(slot) ? kinds_[slot] : Kind::None; }
  Reason reason(int slot) const { return valid(slot) ? reasons_[slot] : Reason::Unused; }

 private:
  static bool valid(int slot) { return slot >= 0 && slot < kSlots; }

  struct Watch {
    bool active;
    bool arrived;
    bool recorded;
    int32_t day;
    int from;
    uint32_t fromSeconds;
    char id[32];
  };

  AutomationSettings settings_;
  Kind kinds_[kSlots];
  bool on_[kSlots];
  bool manual_[kSlots];
  uint32_t manualSince_[kSlots];
  uint32_t holdUntil_[kSlots];  // 0: no hold
  Reason reasons_[kSlots];
  uint32_t emptySince_;
  bool started_;
  bool alarm_;
  uint32_t lastWait_;
  Watch watch_;
};

}  // namespace lab
