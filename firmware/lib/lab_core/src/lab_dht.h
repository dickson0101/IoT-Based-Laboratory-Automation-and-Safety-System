// Reading a DHT11 with a time limit.
//
// The library this replaces read the sensor with interrupts off and waited
// up to a millisecond for every edge, 83 edges in all. A loose wire makes the
// line flicker, so it kept on reading for seconds and the watchdog restarted
// the board, over and over (2026-11-27 and 2026-12-01). Here every edge has
// a short limit and the whole answer a few milliseconds: a bad wire is a
// missing reading, which the board reports as a silent sensor.
#pragma once

#include <stdint.h>

namespace lab {

// The sensor's answer once the start signal is over: 80 us low, 80 us high,
// then 40 bits, each 50 us low and then about 27 us high for a 0 or 70 us
// high for a 1. [level] says whether the line is high, [micros] the time in
// microseconds. False as soon as an edge is late, and after [budgetUs] in
// all, whatever the line does.
template <typename Level, typename Micros>
bool dhtReadBits(Level level, Micros micros, uint8_t out[5], uint32_t budgetUs = 6000) {
  const uint32_t begin = micros();
  auto wait = [&](bool high, uint32_t maxUs, uint32_t &took) {
    const uint32_t from = micros();
    while (level() == high) {
      const uint32_t now = micros();
      if (now - from > maxUs || now - begin > budgetUs) return false;
    }
    took = micros() - from;
    return true;
  };
  uint32_t took = 0;
  // Released line (high), then the sensor's 80 us low and 80 us high. The
  // start of that low is often already past by the time the pin is read
  // (switching the pin takes a while), so these two are not measured: a
  // minimum here threw away good readings (2026-12-02).
  if (!wait(true, 100, took)) return false;
  if (!wait(false, 100, took)) return false;
  if (!wait(true, 100, took)) return false;
  for (int i = 0; i < 5; i++) out[i] = 0;
  for (int bit = 0; bit < 40; bit++) {
    // Each bit starts with about 50 us low; much shorter is a flickering
    // wire, not the sensor.
    if (!wait(false, 80, took) || took < 20) return false;
    uint32_t high = 0;
    if (!wait(true, 100, high)) return false;
    out[bit / 8] = static_cast<uint8_t>((out[bit / 8] << 1) | (high > 45 ? 1 : 0));
  }
  return true;
}

// The five bytes as degrees and percent. False when the checksum is wrong or
// the values cannot be (a noisy wire can make up bits).
inline bool dhtDecode11(const uint8_t d[5], float &celsius, float &humidity) {
  if (static_cast<uint8_t>(d[0] + d[1] + d[2] + d[3]) != d[4]) return false;
  float t = d[2];
  if (d[3] & 0x80) t = -1 - t;
  t += (d[3] & 0x0F) * 0.1f;
  const float h = d[0] + d[1] * 0.1f;
  // All zeros has a right checksum too, but no room is at 0 %.
  if (h < 1 || h > 100 || t < -20 || t > 60) return false;
  celsius = t;
  humidity = h;
  return true;
}

}  // namespace lab
