// Notices a sensor that stopped working or wandered off (spec 5 and A4).
// It reports for the health list. It never changes an alarm or an output.
#pragma once

#include <math.h>
#include <stdint.h>

#include "lab_safety.h"

namespace lab {

enum class Problem : uint8_t {
  TemperatureSilent,
  SmokeFault,
  SmokeHigh,
  SmokeStuck,
};
const int kProblems = 4;

const uint32_t kSilentMs = 120000;
const uint32_t kDriftMs = 1800000;
const uint32_t kStuckMs = 1800000;
// This close under the Low level for half an hour, clean air is about to show
// as gas: Low is set too tight, or the sensor has wandered off.
const int kDriftBelowLowMv = 50;

inline const char *problemKey(int p) {
  static const char *const keys[kProblems] = {"dht", "mq2-fault", "mq2-high", "mq2-stuck"};
  return keys[p];
}

inline const char *problemSensor(int p) {
  static const char *const names[kProblems] = {"DHT11", "MQ-2", "MQ-2", "MQ-2"};
  return names[p];
}

inline const char *problemNote(int p) {
  static const char *const notes[kProblems] = {
      "The temperature sensor has not answered for 2 minutes.",
      "The gas sensor is out of range, so gas cannot be detected.",
      "The gas sensor has read almost Low for 30 minutes. Raise Low in Thresholds, or check its wiring.",
      "The gas sensor has not changed at all for 30 minutes. Check its wiring.",
  };
  return notes[p];
}

// The same in demo mode, where a quiet sensor is reported after 20 seconds.
inline const char *problemDemoNote(int p) {
  static const char *const notes[kProblems] = {
      "The temperature sensor stopped answering.",
      "The gas sensor is out of range, so gas cannot be detected.",
      "The gas sensor reads almost Low. Raise Low in Thresholds, or check its wiring.",
      "The gas sensor has not changed at all. Check its wiring.",
  };
  return notes[p];
}

class Monitor {
 public:
  Monitor() : active_(0), ended_(0), lastMv_(-1) {}

  // One bit for each problem that has just begun. [silentMs] is how long a
  // sensor may stay quiet: shorter in demo mode, so a pulled wire shows
  // within the demonstration.
  uint8_t update(uint32_t now, float tempC, int mv, const Safety &safety,
                 uint32_t silentMs = kSilentMs) {
    const bool calm = !safety.warmingUp() && !safety.fault() && safety.state() == SafetyState::Normal;
    const bool same = mv == lastMv_;
    lastMv_ = mv;
    bool found[kProblems];
    // In the order of Problem.
    found[0] = holds_[0].update(now, isnan(tempC), silentMs);
    found[1] = safety.fault();
    found[2] = holds_[2].update(now, calm && mv > safety.lowMv() - kDriftBelowLowMv, kDriftMs);
    found[3] = holds_[3].update(now, calm && same, kStuckMs);
    uint8_t seen = 0;
    for (int i = 0; i < kProblems; i++) {
      if (found[i]) seen |= 1 << i;
    }
    const uint8_t began = seen & ~active_;
    ended_ = active_ & ~seen;
    active_ = seen;
    return began;
  }

  // One bit for each problem that ended in the last update: the sensor
  // answers again, or the reading is back in range.
  uint8_t ended() const { return ended_; }

 private:
  uint8_t active_;
  uint8_t ended_;
  int lastMv_;
  Hold holds_[kProblems];
};

}  // namespace lab
