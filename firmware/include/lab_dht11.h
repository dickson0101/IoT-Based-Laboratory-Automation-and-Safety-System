// The DHT11 on one pin, read with a time limit (see lab_dht.h): interrupts
// are off for a few milliseconds at most, so a loose wire gives no reading
// instead of a board that restarts.
#pragma once

#include <Arduino.h>

#include "lab_dht.h"

class Dht11 {
 public:
  explicit Dht11(int pin) : pin_(pin) {}

  void begin() { pinMode(pin_, INPUT_PULLUP); }

  // Degrees and percent, or false. The sensor allows one reading every two
  // seconds.
  bool read(float &celsius, float &humidity) {
    // Start signal: at least 18 ms low.
    pinMode(pin_, OUTPUT);
    digitalWrite(pin_, LOW);
    delay(20);
    uint8_t data[5];
    pinMode(pin_, INPUT_PULLUP);
    portENTER_CRITICAL(&mux_);
    const bool ok = lab::dhtReadBits([this] { return digitalRead(pin_) == HIGH; },
                                     [] { return static_cast<uint32_t>(micros()); }, data);
    portEXIT_CRITICAL(&mux_);
    return ok && lab::dhtDecode11(data, celsius, humidity);
  }

 private:
  int pin_;
  portMUX_TYPE mux_ = portMUX_INITIALIZER_UNLOCKED;
};
