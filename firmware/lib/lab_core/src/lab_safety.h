// The lab's safety state machine (spec v2.1, section 1).
//
// No Arduino, Wi-Fi or Firebase in here, so it runs unchanged on the board and
// in the tests on a computer. Times are millis(); subtraction of uint32_t
// keeps working when millis() wraps after 49 days.
#pragma once

#include <math.h>
#include <stdint.h>

namespace lab {

const int kSmokeSuspectMv = 1200;
const int kSmokeStrongMv = 2000;
const int kSmokeClearMv = 1000;
const int kSensorLowMv = 100;    // below: unplugged or broken, never "clean air"
const int kSensorHighMv = 5200;  // above: impossible with a healthy divider
const float kHeatDangerC = 45.0f;
const float kHeatClearC = 40.0f;

// An administrator may move the two alarm levels, only within these limits,
// so nobody can switch an alarm off from a phone. The other levels follow:
// a strong reading is 800 mV above the smoke level, clean air 200 mV below
// it, and a hot room has cooled 5 degrees below its level.
const int kSmokeLevelMinMv = 900;
const int kSmokeLevelMaxMv = 2000;
const int kHeatLevelMinC = 35;
const int kHeatLevelMaxC = 50;

struct AlarmLevels {
  int16_t smokeMv;
  int16_t heatC;
};

inline AlarmLevels defaultLevels() {
  AlarmLevels l;
  l.smokeMv = kSmokeSuspectMv;
  l.heatC = static_cast<int16_t>(kHeatDangerC);
  return l;
}

inline AlarmLevels clampLevels(AlarmLevels l) {
  if (l.smokeMv < kSmokeLevelMinMv) l.smokeMv = kSmokeLevelMinMv;
  if (l.smokeMv > kSmokeLevelMaxMv) l.smokeMv = kSmokeLevelMaxMv;
  if (l.heatC < kHeatLevelMinC) l.heatC = kHeatLevelMinC;
  if (l.heatC > kHeatLevelMaxC) l.heatC = kHeatLevelMaxC;
  return l;
}

const uint32_t kWarmupMs = 180000;
const uint32_t kSuspectAfterMs = 5000;
const uint32_t kConfirmAfterMs = 30000;
const uint32_t kStrongAfterMs = 3000;
const uint32_t kHeatAfterMs = 10000;
const uint32_t kDismissAfterMs = 30000;
const uint32_t kClearAfterMs = 60000;
const uint32_t kFaultAfterMs = 10000;

// "How long has this been true without a break?"
class Hold {
 public:
  Hold() : active_(false), since_(0) {}
  bool update(uint32_t now, bool condition, uint32_t neededMs) {
    if (!condition) {
      active_ = false;
      return false;
    }
    if (!active_) {
      active_ = true;
      since_ = now;
    }
    return now - since_ >= neededMs;
  }
  void reset() { active_ = false; }

 private:
  bool active_;
  uint32_t since_;
};

// The middle of the last five readings, so one spike decides nothing.
class Median5 {
 public:
  Median5() : count_(0), next_(0) {}
  int add(int value) {
    values_[next_] = value;
    next_ = (next_ + 1) % 5;
    if (count_ < 5) count_++;
    int sorted[5];
    for (int i = 0; i < count_; i++) {
      int j = i;
      while (j > 0 && sorted[j - 1] > values_[i]) {
        sorted[j] = sorted[j - 1];
        j--;
      }
      sorted[j] = values_[i];
    }
    return sorted[(count_ - 1) / 2];
  }

 private:
  int values_[5];
  int count_;
  int next_;
};

enum class SafetyState : uint8_t { Normal = 0, Suspected = 1, Confirmed = 2, Clear = 3 };

// What one update changed. Several can happen at once, so they are bits.
enum SafetyEvent : uint16_t {
  kEventNone = 0,
  kEventSuspected = 1 << 0,
  kEventConfirmed = 1 << 1,
  kEventCleared = 1 << 2,
  kEventRelapsed = 1 << 3,
  kEventDismissed = 1 << 4,
  kEventChecked = 1 << 5,
  kEventFaultStarted = 1 << 6,
  kEventFaultEnded = 1 << 7,
  kEventCauseAdded = 1 << 8,
};

const uint8_t kCauseSmoke = 1;
const uint8_t kCauseHeat = 2;

// What survives a power cut.
struct SafetySnapshot {
  uint8_t state;
  uint8_t causes;
};

class Safety {
 public:
  Safety()
      : state_(SafetyState::Normal),
        causes_(0),
        startedAt_(0),
        warm_(false),
        fault_(false),
        lastMv_(0),
        lastTempC_(NAN) {
    setLevels(defaultLevels());
  }

  // Takes effect at once, also in the middle of an event.
  void setLevels(AlarmLevels levels) {
    const AlarmLevels l = clampLevels(levels);
    suspectMv_ = l.smokeMv;
    strongMv_ = l.smokeMv + (kSmokeStrongMv - kSmokeSuspectMv);
    clearMv_ = l.smokeMv - (kSmokeSuspectMv - kSmokeClearMv);
    heatDangerC_ = l.heatC;
    heatClearC_ = l.heatC - (kHeatDangerC - kHeatClearC);
  }

  void begin(uint32_t now) {
    startedAt_ = now;
    warm_ = false;
  }

  // A power cut or watchdog restart must not silence an alarm.
  void restore(const SafetySnapshot &saved) {
    if (saved.state > static_cast<uint8_t>(SafetyState::Clear)) return;
    state_ = static_cast<SafetyState>(saved.state);
    causes_ = saved.causes & (kCauseSmoke | kCauseHeat);
    if (state_ == SafetyState::Normal) {
      causes_ = 0;
    } else if (causes_ == 0) {
      causes_ = kCauseSmoke;
    }
  }

  SafetySnapshot snapshot() const {
    SafetySnapshot saved;
    saved.state = static_cast<uint8_t>(state_);
    saved.causes = causes_;
    return saved;
  }

  // Call about once a second. `mv` is the median MQ-2 reading; `tempC` is NAN
  // when the DHT11 did not answer.
  uint16_t update(uint32_t now, int mv, float tempC) {
    if (!warm_ && now - startedAt_ >= kWarmupMs) warm_ = true;
    lastMv_ = mv;
    lastTempC_ = tempC;

    const bool sensorOk = mv >= kSensorLowMv;
    const bool tempOk = !isnan(tempC);
    uint16_t events = kEventNone;

    const bool sustained = suspectHold_.update(now, warm_ && mv > suspectMv_, kSuspectAfterMs);
    const bool strong = strongHold_.update(now, warm_ && mv > strongMv_, kStrongAfterMs);
    // One failed DHT11 read must not restart the 10 seconds.
    bool hot = false;
    if (tempOk) hot = heatHold_.update(now, tempC >= heatDangerC_, kHeatAfterMs);

    if (state_ == SafetyState::Normal) {
      if (strong || hot) {
        causes_ = (strong ? kCauseSmoke : 0) | (hot ? kCauseHeat : 0);
        enter(SafetyState::Confirmed);
        events |= kEventConfirmed;
      } else if (sustained) {
        causes_ = kCauseSmoke;
        enter(SafetyState::Suspected);
        confirmHold_.update(now, true, kConfirmAfterMs);
        events |= kEventSuspected;
      }
    } else if (state_ == SafetyState::Suspected) {
      const bool lasted = confirmHold_.update(now, warm_ && mv > suspectMv_, kConfirmAfterMs);
      const bool gone =
          dismissHold_.update(now, warm_ && sensorOk && mv < clearMv_, kDismissAfterMs);
      if (strong || lasted || hot) {
        if (hot) causes_ |= kCauseHeat;
        enter(SafetyState::Confirmed);
        events |= kEventConfirmed;
      } else if (gone) {
        causes_ = 0;
        enter(SafetyState::Normal);
        events |= kEventDismissed;
      }
    } else {
      // Confirmed or Clear: another cause can join, none can leave.
      uint8_t added = 0;
      if ((strong || sustained) && !(causes_ & kCauseSmoke)) added |= kCauseSmoke;
      if (hot && !(causes_ & kCauseHeat)) added |= kCauseHeat;
      if (added) {
        causes_ |= added;
        events |= kEventCauseAdded;
      }
      if (state_ == SafetyState::Confirmed) {
        if (clearHold_.update(now, readingsRecovered(), kClearAfterMs)) {
          enter(SafetyState::Clear);
          events |= kEventCleared;
        }
      } else if (strong || sustained || hot) {
        enter(SafetyState::Confirmed);
        events |= kEventRelapsed;
      }
    }

    // Worked out last and kept apart: a fault never changes the alarm itself.
    const bool outOfRange = mv < kSensorLowMv || mv > kSensorHighMv;
    if (!fault_ && faultHold_.update(now, outOfRange, kFaultAfterMs)) {
      fault_ = true;
      events |= kEventFaultStarted;
    } else if (fault_ && faultEndHold_.update(now, !outOfRange, kFaultAfterMs)) {
      fault_ = false;
      faultHold_.reset();
      faultEndHold_.reset();
      events |= kEventFaultEnded;
    }
    return events;
  }

  // True only while the air and temperature are back to normal right now.
  bool canCheckRoom() const { return state_ == SafetyState::Clear && readingsRecovered(); }

  uint16_t checkRoom() {
    if (!canCheckRoom()) return kEventNone;
    causes_ = 0;
    enter(SafetyState::Normal);
    suspectHold_.reset();
    strongHold_.reset();
    heatHold_.reset();
    return kEventChecked;
  }

  SafetyState state() const { return state_; }
  uint8_t causes() const { return causes_; }
  bool fault() const { return fault_; }
  bool warmingUp() const { return !warm_; }
  // The alarm holds until someone checks the room, so Clear still counts.
  bool alarmActive() const {
    return state_ == SafetyState::Confirmed || state_ == SafetyState::Clear;
  }

 private:
  bool readingsRecovered() const {
    // A dead or still-warming sensor is not evidence of clean air. A heat-only
    // alarm does not need the MQ-2 to agree, unless that sensor reads smoke.
    if (causes_ & kCauseSmoke) {
      if (!warm_ || lastMv_ < kSensorLowMv || lastMv_ >= clearMv_) return false;
    } else if (warm_ && lastMv_ > suspectMv_) {
      return false;
    }
    if (causes_ & kCauseHeat) {
      if (isnan(lastTempC_) || lastTempC_ >= heatClearC_) return false;
    } else if (!isnan(lastTempC_) && lastTempC_ >= heatDangerC_) {
      return false;
    }
    return true;
  }

  void enter(SafetyState next) {
    state_ = next;
    confirmHold_.reset();
    dismissHold_.reset();
    clearHold_.reset();
  }

  SafetyState state_;
  uint8_t causes_;
  int suspectMv_, strongMv_, clearMv_;
  float heatDangerC_, heatClearC_;
  uint32_t startedAt_;
  bool warm_;
  bool fault_;
  int lastMv_;
  float lastTempC_;
  Hold suspectHold_, strongHold_, heatHold_;
  Hold confirmHold_, dismissHold_, clearHold_;
  Hold faultHold_, faultEndHold_;
};

}  // namespace lab
