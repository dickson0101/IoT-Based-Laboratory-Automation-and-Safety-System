// Just enough of the ESP32 to run src/controller.cpp on a computer.
#pragma once

#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <time.h>

#include <functional>
#include <map>
#include <string>
#include <vector>

namespace fake {
extern uint64_t ms;
extern uint64_t bootMs;
extern time_t wallBase;  // 0: the clock is not set
extern int pins[50];
extern int mq2Mv;  // at the sensor, before the divider
extern float tempC;
extern uint64_t stopAt;
extern std::map<std::string, std::vector<uint8_t>> flash;
extern bool flashBroken;
struct Stop {};
inline time_t now(time_t *) { return wallBase == 0 ? 0 : wallBase + static_cast<time_t>(ms / 1000); }
}  // namespace fake

#define time(x) fake::now(x)
#define HIGH 1
#define LOW 0
#define OUTPUT 1
#define INPUT_PULLDOWN 2
#define ADC_11db 3
#define DHT11 11
#define constrain(v, lo, hi) ((v) < (lo) ? (lo) : ((v) > (hi) ? (hi) : (v)))
#define pdMS_TO_TICKS(x) (x)
#define portMAX_DELAY 0xFFFFFFFFu

inline uint32_t millis() { return static_cast<uint32_t>(fake::ms - fake::bootMs); }
inline int64_t esp_timer_get_time() { return static_cast<int64_t>((fake::ms - fake::bootMs) * 1000); }
inline uint32_t esp_random() {
  static uint32_t value = 7;
  value = value * 1103515245u + 12345u;
  return value;
}
inline void pinMode(int, int) {}
inline void digitalWrite(int pin, int value) { fake::pins[pin] = value; }
inline int digitalRead(int pin) { return fake::pins[pin]; }
inline int analogReadMilliVolts(int) { return fake::mq2Mv / 2; }
inline void analogSetPinAttenuation(int, int) {}
inline void delayMicroseconds(int) {}
inline void esp_task_wdt_init(int, bool) {}
inline void esp_task_wdt_add(void *) {}
inline void esp_task_wdt_reset() {}
inline struct tm *gmtime_r(const time_t *t, struct tm *out) {
  gmtime_s(out, t);
  return out;
}

typedef int *SemaphoreHandle_t;
inline SemaphoreHandle_t xSemaphoreCreateMutex() {
  static int depth = 0;
  return &depth;
}
// The real mutex would hang on a second take, so that is a failure here.
inline void xSemaphoreTake(SemaphoreHandle_t lock, uint32_t) {
  if (++*lock != 1) {
    printf("FAIL the lock was taken twice\n");
    exit(1);
  }
}
inline void xSemaphoreGive(SemaphoreHandle_t lock) { --*lock; }
inline void xTaskCreatePinnedToCore(void (*)(void *), const char *, int, void *, int, void *, int) {}
inline void vTaskDelay(int ticks) {
  fake::ms += ticks;
  if (fake::ms >= fake::stopAt) throw fake::Stop();
}

struct FakeSerial {
  void println(const char *) {}
  void printf(const char *, ...) {}
};
extern FakeSerial Serial;

class DHT {
 public:
  DHT(int, int) {}
  void begin() {}
  float readTemperature() { return fake::tempC; }
  float readHumidity() { return 60.0f; }
};

class Preferences {
 public:
  bool begin(const char *, bool) { return true; }
  size_t getBytesLength(const char *key) {
    auto found = fake::flash.find(key);
    return found == fake::flash.end() ? 0 : found->second.size();
  }
  size_t getBytes(const char *key, void *out, size_t size) {
    memcpy(out, fake::flash[key].data(), size);
    return size;
  }
  size_t putBytes(const char *key, const void *in, size_t size) {
    if (fake::flashBroken) return 0;
    const uint8_t *bytes = static_cast<const uint8_t *>(in);
    fake::flash[key].assign(bytes, bytes + size);
    return size;
  }
  bool remove(const char *key) { return fake::flash.erase(key) > 0; }
  bool isKey(const char *key) { return fake::flash.count(key) > 0; }
};
