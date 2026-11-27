// Notices a sensor that stopped working or wandered off (spec 5 and A4).
// It reports for the health list. It never changes an alarm or an output.
#pragma once

#include <math.h>
#include <stdint.h>

#include "lab_safety.h"

namespace lab {

enum class Problem : uint8_t { TemperatureSilent, LightSilent, SmokeFault, SmokeHigh, SmokeStuck };
const int kProblems = 5;

const uint32_t kSilentMs = 120000;
const uint32_t kDriftMs = 1800000;
const uint32_t kStuckMs = 1800000;
// Clean air reads 500-600 mV here. A broken lower divider leg doubles that.
const int kDriftMv = 800;

inline const char *problemKey(int p) {
  static const char *const keys[kProblems] = {"dht", "lux", "mq2-fault", "mq2-high", "mq2-stuck"};
  return keys[p];
}

inline const char *problemSensor(int p) {
  static const char *const names[kProblems] = {"DHT11", "BH1750", "MQ-2", "MQ-2", "MQ-2"};
  return names[p];
}

inline const char *problemNote(int p) {
  static const char *const notes[kProblems] = {
      "The temperature sensor has not answered for 2 minutes.",
      "The light sensor has not answered for 2 minutes.",
      "The smoke sensor is out of range, so smoke cannot be detected.",
      "The smoke sensor has read high for 30 minutes with no alarm. Check its divider wiring.",
      "The smoke sensor has not changed at all for 30 minutes. Check its wiring.",
  };
  return notes[p];
}

// The same in demo mode, where a quiet sensor is reported after 20 seconds.
inline const char *problemDemoNote(int p) {
  static const char *const notes[kProblems] = {
      "The temperature sensor stopped answering.",
      "The light sensor stopped answering.",
      "The smoke sensor is out of range, so smoke cannot be detected.",
      "The smoke sensor reads high with no alarm. Check its divider wiring.",
      "The smoke sensor has not changed at all. Check its wiring.",
  };
  return notes[p];
}

class Monitor {
 public:
  Monitor() : active_(0), ended_(0), lastMv_(-1) {}

  // One bit for each problem that has just begun. [silentMs] is how long a
  // sensor may stay quiet: shorter in demo mode, so a pulled wire shows
  // within the demonstration.
  uint8_t update(uint32_t now, float tempC, float lux, int mv, const Safety &safety,
                 uint32_t silentMs = kSilentMs) {
    const bool calm = !safety.warmingUp() && !safety.fault() && safety.state() == SafetyState::Normal;
    const bool same = mv == lastMv_;
    lastMv_ = mv;
    bool found[kProblems];
    found[0] = holds_[0].update(now, isnan(tempC), silentMs);
    found[1] = holds_[1].update(now, lux < 0, silentMs);
    found[2] = safety.fault();
    found[3] = holds_[3].update(now, calm && mv >= kDriftMv, kDriftMs);
    found[4] = holds_[4].update(now, calm && same, kStuckMs);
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
