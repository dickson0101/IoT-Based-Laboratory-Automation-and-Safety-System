// A5, the closing check: once a day, after the last class or booking has
// ended and the room has stayed empty for a while, the board photographs the
// room so AI can list anything left out. The lights are held on briefly so
// the photo is not dark. Nothing here touches safety.
#pragma once

#include <stdint.h>

#include "lab_schedule.h"

namespace lab {

// How long the lights stay on for the photo at most.
const uint32_t kClosingHoldSeconds = 20;

class ClosingCheck {
 public:
  struct Input {
    int32_t day;     // days since 1970 in lab time; negative: no clock
    int16_t minute;  // minute of the day; negative: no clock
    uint32_t nowSeconds;
    bool occupied;
    bool alarm;  // any smoke or heat event: no check then
    const Session *sessions;
    int sessionCount;
    uint32_t emptyWaitSeconds;  // how long the room must have been empty
  };

  // Call every second. True once, at the moment the photo should be taken.
  bool tick(const Input &in) {
    if (holding_ && in.nowSeconds >= holdUntil_) holding_ = false;
    if (in.day < 0 || in.minute < 0 || in.day == doneDay_) return false;

    int lastEnd = -1;
    for (int i = 0; i < in.sessionCount; i++) {
      if (in.sessions[i].end > lastEnd) lastEnd = in.sessions[i].end;
    }
    // No class or booking today: nothing to close after.
    if (lastEnd < 0 || in.minute < lastEnd || in.occupied || in.alarm) {
      empty_ = false;
      return false;
    }
    if (!empty_) {
      empty_ = true;
      emptySince_ = in.nowSeconds;
    }
    if (in.nowSeconds - emptySince_ < in.emptyWaitSeconds) return false;

    doneDay_ = in.day;
    empty_ = false;
    holding_ = true;
    holdUntil_ = in.nowSeconds + kClosingHoldSeconds;
    return true;
  }

  // The lights should be on for the photo.
  bool holdingLights(uint32_t nowSeconds) const { return holding_ && nowSeconds < holdUntil_; }

  // The photo is taken (or could not be): the lights go back to automation.
  void photoTaken() { holding_ = false; }

  // Demo mode starts: the check may run again the same day.
  void allowAgain() {
    doneDay_ = -1;
    empty_ = false;
  }

 private:
  int32_t doneDay_ = -1;
  bool empty_ = false;
  uint32_t emptySince_ = 0;
  bool holding_ = false;
  uint32_t holdUntil_ = 0;
};

}  // namespace lab
