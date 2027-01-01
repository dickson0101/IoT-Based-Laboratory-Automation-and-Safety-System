// The lab's safety state machine (spec v2.1, section 1).
//
// No Arduino, Wi-Fi or Firebase in here, so it runs unchanged on the board and
// in the tests on a computer. Times are millis(); subtraction of uint32_t
// keeps working when millis() wraps after 49 days.
#pragma once

#include <math.h>
#include <stdint.h>

namespace lab {

// The three gas levels are told apart by how strong the reading is
// (2026-12-22). An administrator moves one number; it is stored as the High
// level, and Medium and Low lie a fixed step below it.
const int kGasHighMv = 1200;
const int kMediumBelowHighMv = 300;
const int kLowBelowHighMv = 500;
const int kSensorLowMv = 100;    // below: unplugged or broken, never "clean air"
const int kSensorHighMv = 5200;  // above: impossible with a healthy divider
const float kHeatDangerC = 45.0f;
const float kHeatClearC = 40.0f;

// The alarm levels move only within these limits, so nobody can switch an
// alarm off from a phone. A hot room has cooled 5 degrees below its level.
const int kGasHighMinMv = 900;
const int kGasHighMaxMv = 4000;
const int kHeatLevelMinC = 30;
const int kHeatLevelMaxC = 50;

// Low     above the Low level for 5 s (Suspected): shown in the app only.
// Medium  above the Medium level for 5 s (Confirmed): technicians told.
// High    above the High level for 30 s, too hot, a technician pressed Raise
//         to High, or a Medium nobody dealt with for 10 minutes: everybody
//         is told.
// A strong reading does not pass through Low first. Low and Medium close by
// themselves once the air is normal again (2026-12-22). High never does: a
// technician closes it, at any time, as he or she judges it.
const uint32_t kGasAfterMs = 5000;
const uint32_t kHighAfterMs = 30000;
const uint32_t kUnattendedMs = 10UL * 60 * 1000;

// Closed while the reading is still up: that same gas raises no new alarm.
// The air must first go back to normal; gas rising again after that is a new
// alarm. Two things still raise one at once: a room getting hotter, and gas
// reaching High when it was closed below High.
const float kPauseRiseC = 3.0f;

struct AlarmLevels {
  int16_t gasHighMv;
  int16_t heatC;
};

inline AlarmLevels defaultLevels() {
  AlarmLevels l;
  l.gasHighMv = kGasHighMv;
  l.heatC = static_cast<int16_t>(kHeatDangerC);
  return l;
}

inline AlarmLevels clampLevels(AlarmLevels l) {
  if (l.gasHighMv < kGasHighMinMv) l.gasHighMv = kGasHighMinMv;
  if (l.gasHighMv > kGasHighMaxMv) l.gasHighMv = kGasHighMaxMv;
  if (l.heatC < kHeatLevelMinC) l.heatC = kHeatLevelMinC;
  if (l.heatC > kHeatLevelMaxC) l.heatC = kHeatLevelMaxC;
  return l;
}

// A cold MQ-2 reads far too high and falls slowly, longer the longer it was
// off (2320 mV in clean air after 3 minutes, 2026-12-28). So 3 minutes is only
// the least: gas counts once the reading has settled.
//   30 s at or below Low:                 ready.
//   Above Low, one minute to the next:
//     well up on the lowest minute:       gas, not a cold sensor. Ready.
//     still falling:                      wait, 30 minutes at most.
//     jumping about:                      wait, 10 minutes at most.
//     steady:                             ready, so a leak already there when
//                                         the board starts is still told.
const uint32_t kWarmupMs = 180000;
const uint32_t kWarmupJumpyMaxMs = 10UL * 60 * 1000;
const uint32_t kWarmupMaxMs = 30UL * 60 * 1000;
const uint32_t kWarmupCalmMs = 30000;
const uint32_t kWarmupStepMs = 60000;
const int kWarmupFallMv = 10;    // lower than the minute before by this: falling
const int kWarmupJumpMv = 200;   // highest to lowest within a minute: jumping
const int kWarmupRiseMv = 100;   // above the lowest minute by this: gas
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

// Whether the gas sensor has settled after a start (see kWarmupMs).
class Warmup {
 public:
  Warmup() { begin(0); }
  void begin(uint32_t now) {
    startedAt_ = minuteAt_ = now;
    ready_ = false;
    previous_ = lowest_ = -1;
    calm_.reset();
    clearMinute();
  }

  // Called with every reading; true from the moment the sensor can be believed.
  bool update(uint32_t now, int mv, int lowMv) {
    if (ready_) return true;
    const uint32_t age = now - startedAt_;
    const bool calm = calm_.update(now, mv <= lowMv, kWarmupCalmMs);

    bool minuteOver = false;
    int average = 0, spread = 0;
    if (now - minuteAt_ >= kWarmupStepMs && count_ > 0) {
      minuteOver = true;
      average = static_cast<int>(sum_ / count_);
      spread = highest_ - least_;
      minuteAt_ = now;
      clearMinute();
    }
    sum_ += mv;
    count_++;
    if (mv > highest_) highest_ = mv;
    if (mv < least_) least_ = mv;

    if (minuteOver) {
      const bool rising = lowest_ >= 0 && average >= lowest_ + kWarmupRiseMv;
      const bool falling = previous_ < 0 || average <= previous_ - kWarmupFallMv;
      const bool jumping = spread > kWarmupJumpMv && age < kWarmupJumpyMaxMs;
      if (age >= kWarmupMs && (rising || (!falling && !jumping))) ready_ = true;
      previous_ = average;
      if (lowest_ < 0 || average < lowest_) lowest_ = average;
    }
    if ((age >= kWarmupMs && calm) || age >= kWarmupMaxMs) ready_ = true;
    return ready_;
  }

 private:
  void clearMinute() {
    sum_ = 0;
    count_ = 0;
    highest_ = -32768;
    least_ = 32767;
  }

  uint32_t startedAt_, minuteAt_;
  bool ready_;
  int32_t sum_;
  int count_, highest_, least_;
  int previous_, lowest_;  // averages of a minute; -1: none yet
  Hold calm_;
};

enum class SafetyState : uint8_t { Normal = 0, Suspected = 1, Confirmed = 2, Clear = 3, Paused = 4 };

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
  kEventPaused = 1 << 9,
  kEventPauseEnded = 1 << 10,
  kEventEscalated = 1 << 11,  // Medium became High
};

// What the app shows: none, Low, Medium or High.
enum class GasLevel : uint8_t { None = 0, Low = 1, Medium = 2, High = 3 };

const uint8_t kCauseSmoke = 1;
const uint8_t kCauseHeat = 2;

// What survives a power cut.
struct SafetySnapshot {
  uint8_t state;
  uint8_t causes;
  int16_t pausedMv;     // the reading a quiet watch started from
  uint8_t high;         // the alarm had reached High
  int16_t pausedTenthC; // the temperature it started from, tenths; -32768: none
};

class Safety {
 public:
  Safety()
      : state_(SafetyState::Normal),
        causes_(0),
        warm_(false),
        fault_(false),
        lastMv_(0),
        lastTempC_(NAN),
        pausedMv_(0),
        pausedTempC_(NAN),
        high_(false),
        highFrom_(0) {
    setLevels(defaultLevels());
  }

  // Takes effect at once, also in the middle of an event.
  void setLevels(AlarmLevels levels) {
    const AlarmLevels l = clampLevels(levels);
    highMv_ = l.gasHighMv;
    mediumMv_ = highMv_ - kMediumBelowHighMv;
    lowMv_ = highMv_ - kLowBelowHighMv;
    heatDangerC_ = l.heatC;
    heatClearC_ = l.heatC - (kHeatDangerC - kHeatClearC);
  }

  void begin(uint32_t now) {
    warmup_.begin(now);
    warm_ = false;
    highFrom_ = now;  // a Medium alarm kept over a restart counts again
  }

  // A power cut or watchdog restart must not silence an alarm.
  void restore(const SafetySnapshot &saved) {
    if (saved.state > static_cast<uint8_t>(SafetyState::Paused)) return;
    state_ = static_cast<SafetyState>(saved.state);
    causes_ = saved.causes & (kCauseSmoke | kCauseHeat);
    high_ = false;
    if (state_ == SafetyState::Normal) {
      causes_ = 0;
    } else if (state_ == SafetyState::Paused) {
      if (causes_ == 0) causes_ = kCauseSmoke;
      pausedMv_ = saved.pausedMv;
      pausedTempC_ = saved.pausedTenthC == -32768 ? NAN : saved.pausedTenthC / 10.0f;
    } else {
      if (causes_ == 0) causes_ = kCauseSmoke;
      // Heat is always High; so is anything that had been.
      high_ = saved.high != 0 || (causes_ & kCauseHeat);
    }
  }

  SafetySnapshot snapshot() const {
    SafetySnapshot saved;
    saved.state = static_cast<uint8_t>(state_);
    saved.causes = causes_;
    const bool paused = state_ == SafetyState::Paused;
    saved.pausedMv = static_cast<int16_t>(paused ? pausedMv_ : 0);
    saved.high = high_ ? 1 : 0;
    saved.pausedTenthC = paused && !isnan(pausedTempC_)
                             ? static_cast<int16_t>(lroundf(pausedTempC_ * 10.0f))
                             : static_cast<int16_t>(-32768);
    return saved;
  }

  // Call about once a second. `mv` is the median MQ-2 reading; `tempC` is NAN
  // when the DHT11 did not answer. `highAfterMs`: how long gas must stay above
  // the High level, shorter in demo mode.
  uint16_t update(uint32_t now, int mv, float tempC, uint32_t highAfterMs = kHighAfterMs) {
    warm_ = warmup_.update(now, mv, lowMv_);
    lastMv_ = mv;
    lastTempC_ = tempC;

    const bool sensorOk = mv >= kSensorLowMv && mv <= kSensorHighMv;
    const bool tempOk = !isnan(tempC);
    uint16_t events = kEventNone;

    const bool low = lowHold_.update(now, warm_ && mv > lowMv_, kGasAfterMs);
    const bool medium = mediumHold_.update(now, warm_ && mv > mediumMv_, kGasAfterMs);
    const bool strong = highHold_.update(now, warm_ && mv > highMv_, highAfterMs);
    // One failed DHT11 read must not restart the 10 seconds.
    bool hot = false;
    if (tempOk) hot = heatHold_.update(now, tempC >= heatDangerC_, kHeatAfterMs);

    if (state_ == SafetyState::Normal || state_ == SafetyState::Suspected) {
      const bool gone = dismissHold_.update(now, sensorOk && airNormal(), kDismissAfterMs);
      if (hot || medium || strong) {
        if (medium || strong) causes_ |= kCauseSmoke;
        if (hot) causes_ |= kCauseHeat;
        events |= raise(now, hot || strong);
      } else if (state_ == SafetyState::Normal) {
        if (low) {
          causes_ = kCauseSmoke;
          enter(SafetyState::Suspected);
          events |= kEventSuspected;
        }
      } else if (gone) {
        causes_ = 0;
        enter(SafetyState::Normal);
        events |= kEventDismissed;
      }
    } else if (state_ == SafetyState::Paused) {
      // Quiet until the air is normal again, unless it gets worse than what
      // was closed: gas reaching High, or more heat. Closed while too hot:
      // only a further rise starts a new alarm.
      const bool hotter =
          hot && (isnan(pausedTempC_) || pausedTempC_ < heatDangerC_ ||
                  (tempOk && tempC >= pausedTempC_ + kPauseRiseC));
      const bool stronger = strong && pausedMv_ <= highMv_;
      if (hotter || stronger) {
        causes_ = (hotter ? kCauseHeat : 0) | (stronger ? kCauseSmoke : 0);
        events |= raise(now, true);  // a new alarm, with its own messages
      } else if (clearHold_.update(now, readingsRecovered(), kClearAfterMs)) {
        causes_ = 0;
        enter(SafetyState::Normal);
        events |= kEventPauseEnded;
      }
    } else {
      // Confirmed or Clear: another cause can join, none can leave.
      uint8_t added = 0;
      if (medium && !(causes_ & kCauseSmoke)) added |= kCauseSmoke;
      if (hot && !(causes_ & kCauseHeat)) added |= kCauseHeat;
      if (added) {
        causes_ |= added;
        events |= kEventCauseAdded;
      }
      // Medium becomes High: stronger gas, heat, or 10 minutes on with the
      // air still not back to normal.
      if (!high_ && (strong || hot || (now - highFrom_ >= kUnattendedMs && !readingsRecovered()))) {
        high_ = true;
        events |= kEventEscalated;
      }
      if (!high_) {
        // Medium: normal air for a minute closes it, nobody has to.
        if (clearHold_.update(now, readingsRecovered(), kClearAfterMs)) {
          causes_ = 0;
          enter(SafetyState::Normal);
          events |= kEventDismissed;
        }
      } else if (state_ == SafetyState::Confirmed) {
        if (clearHold_.update(now, readingsRecovered(), kClearAfterMs)) {
          enter(SafetyState::Clear);
          events |= kEventCleared;
        }
      } else if (low || hot) {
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

  // A technician may close an alarm at any time: the board does not wait
  // for the readings to fall.
  bool canCheckRoom() const { return alarmActive(); }

  // Closes the alarm. Air already normal: back to Normal. Still high: a
  // quiet watch (Paused) that ends once the air is normal again.
  uint16_t checkRoom() {
    if (!canCheckRoom()) return kEventNone;
    const bool wasHighGas = high_ && (causes_ & kCauseSmoke);
    high_ = false;
    if (readingsRecovered()) {
      causes_ = 0;
      enter(SafetyState::Normal);
      lowHold_.reset();
      mediumHold_.reset();
      highHold_.reset();
      heatHold_.reset();
      return kEventChecked;
    }
    // A High gas alarm that was closed stays quiet, even if the reading
    // happened to dip as it was closed.
    pausedMv_ = wasHighGas && lastMv_ <= highMv_ ? highMv_ + 1 : lastMv_;
    pausedTempC_ = lastTempC_;
    enter(SafetyState::Paused);
    return kEventChecked | kEventPaused;
  }

  // A technician found a real problem (or fire): High at once.
  bool canEscalate() const { return alarmActive() && !high_; }

  uint16_t escalate() {
    if (!canEscalate()) return kEventNone;
    high_ = true;
    return kEventEscalated;
  }

  bool high() const { return alarmActive() && high_; }

  GasLevel level() const {
    if (state_ == SafetyState::Suspected) return GasLevel::Low;
    if (!alarmActive()) return GasLevel::None;
    return high_ ? GasLevel::High : GasLevel::Medium;
  }

  int lowMv() const { return lowMv_; }
  int pausedMv() const { return pausedMv_; }

  SafetyState state() const { return state_; }
  uint8_t causes() const { return causes_; }
  bool fault() const { return fault_; }
  bool warmingUp() const { return !warm_; }
  // High holds until someone checks the room, so Clear still counts.
  bool alarmActive() const {
    return state_ == SafetyState::Confirmed || state_ == SafetyState::Clear;
  }

 private:
  bool readingsRecovered() const {
    // A dead or still-warming sensor is not evidence of clean air. A heat-only
    // alarm does not need the MQ-2 to agree, unless that sensor reads smoke.
    if (causes_ & kCauseSmoke) {
      if (lastMv_ < kSensorLowMv || !airNormal()) return false;
    } else if (warm_ && lastMv_ > lowMv_) {
      return false;
    }
    if (causes_ & kCauseHeat) {
      if (isnan(lastTempC_) || lastTempC_ >= heatClearC_) return false;
    } else if (!isnan(lastTempC_) && lastTempC_ >= heatDangerC_) {
      return false;
    }
    return true;
  }

  // Not even Low.
  bool airNormal() const { return warm_ && lastMv_ <= lowMv_; }

  // A new alarm: Medium, or High straight away.
  uint16_t raise(uint32_t now, bool atOnce) {
    enter(SafetyState::Confirmed);
    high_ = atOnce;
    highFrom_ = now;
    return atOnce ? (kEventConfirmed | kEventEscalated) : kEventConfirmed;
  }

  void enter(SafetyState next) {
    state_ = next;
    dismissHold_.reset();
    clearHold_.reset();
  }

  SafetyState state_;
  uint8_t causes_;
  int lowMv_, mediumMv_, highMv_;
  float heatDangerC_, heatClearC_;
  Warmup warmup_;
  bool warm_;
  bool fault_;
  int lastMv_;
  float lastTempC_;
  int pausedMv_;
  float pausedTempC_;
  bool high_;
  uint32_t highFrom_;  // when this alarm started counting towards High
  Hold lowHold_, mediumHold_, highHold_, heatHold_;
  Hold dismissHold_, clearHold_;
  Hold faultHold_, faultEndHold_;
};

}  // namespace lab
