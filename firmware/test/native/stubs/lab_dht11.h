// The DHT11 in the tests: whatever fake::tempC says; NAN is a silent sensor.
#pragma once

#include <math.h>

#include "fake_board.h"

class Dht11 {
 public:
  explicit Dht11(int) {}
  void begin() {}
  bool read(float &celsius, float &humidity) {
    if (isnan(fake::tempC)) return false;
    celsius = fake::tempC;
    humidity = 60.0f;
    return true;
  }
};
