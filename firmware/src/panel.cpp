#include "panel.h"

#include <Adafruit_GFX.h>
#include <Adafruit_SSD1306.h>
#include <BH1750.h>
#include <WiFi.h>
#include <Wire.h>

#include "config.h"
#include "controller.h"

namespace {

const uint8_t OLED_ADDRESS = 0x3C;
const int PAGE_COUNT = 2;

BH1750 lightMeter(0x23);
// Only draws into memory: the picture is sent the SH1106 way below, and the
// library must not restart the I2C bus (that hung the board before).
Adafruit_SSD1306 oled(128, 64, &Wire, -1);

bool oledReady = false;
volatile int page = 0;
volatile uint32_t lockedNoticeAt = 0;
TaskHandle_t panelTaskHandle = nullptr;

// Only panelTask touches I2C, so the bus needs no lock.
bool command(uint8_t value) {
  Wire.beginTransmission(OLED_ADDRESS);
  Wire.write(0x00);
  Wire.write(value);
  return Wire.endTransmission() == 0;
}

// Sent every few seconds, so a screen whose wire came loose wakes up again.
bool wake() {
  const uint8_t settings[] = {0xD5, 0x80, 0xA8, 0x3F, 0xD3, 0x00, 0x40, 0xAD, 0x8B,
                              0xA1, 0xC8, 0xDA, 0x12, 0x81, 0xCF, 0xD9, 0x1F, 0xDB,
                              0x40, 0x32, 0x8D, 0x14, 0xA4, 0xA6, 0xAF};
  for (uint8_t value : settings) {
    if (!command(value)) return false;
  }
  return true;
}

// The SH1106 has 132 columns; the 128 visible ones start at 2.
void show() {
  uint8_t *buffer = oled.getBuffer();
  for (uint8_t band = 0; band < 8; band++) {
    if (!command(0xB0 + band) || !command(0x02) || !command(0x10)) return;
    for (uint8_t x = 0; x < 128; x += 16) {
      Wire.beginTransmission(OLED_ADDRESS);
      Wire.write(0x40);
      Wire.write(buffer + band * 128 + x, 16);
      if (Wire.endTransmission() != 0) return;
    }
  }
}

void text(int x, int y, const char *value, int size = 1) {
  oled.setTextSize(size);
  oled.setCursor(x, y);
  oled.print(value);
}

void centred(int y, const char *value, int size) {
  text((128 - static_cast<int>(strlen(value)) * 6 * size) / 2, y, value, size);
}

void drawHeader(const char *title, const char *right) {
  oled.setTextColor(SSD1306_WHITE);
  text(0, 0, title);
  text(128 - static_cast<int>(strlen(right)) * 6, 0, right);
  oled.drawFastHLine(0, 10, 128, SSD1306_WHITE);
}

void drawStatus(const Status &s) {
  drawHeader(LAB_LABEL,
             s.demo ? "DEMO" : (WiFi.status() == WL_CONNECTED ? "online" : "offline"));

  const char *verdict;
  bool danger = false;
  if (s.safety == lab::SafetyState::Confirmed) {
    verdict = (s.causes & lab::kCauseSmoke) ? "SMOKE!" : "TOO HOT";
    danger = true;
  } else if (s.safety == lab::SafetyState::Clear) {
    verdict = "CHECK ROOM";
    danger = true;
  } else if (s.safety == lab::SafetyState::Suspected) {
    verdict = "SMOKE?";
  } else if (s.fault) {
    verdict = "SENSOR?";  // not SAFE: it cannot smell smoke right now
  } else if (s.warmingUp) {
    verdict = "Warming up";
  } else {
    verdict = "SAFE";
  }
  if (danger) {
    oled.fillRect(0, 12, 128, 20, SSD1306_WHITE);
    oled.setTextColor(SSD1306_BLACK);
  }
  centred(15, verdict, 2);
  oled.setTextColor(SSD1306_WHITE);

  char line[lab::kOledColumns + 1];
  if (isnan(s.temperature) || isnan(s.humidity)) {
    snprintf(line, sizeof(line), "--.- C  -- %%");
  } else {
    snprintf(line, sizeof(line), "%.1f C  %.0f %%", s.temperature, s.humidity);
  }
  text(0, 35, line);
  text(0, 45, s.occupied ? "In use" : "Empty");
  if (millis() - lockedNoticeAt < 3000 && lockedNoticeAt != 0) {
    text(0, 56, "Cooling locked: alarm");
  } else {
    text(0, 56, s.scheduleLine);
  }
}

void drawDevices(const Status &s) {
  drawHeader("DEVICES", "2/2");
  for (int i = 0; i < lab::kSlots; i++) {
    if (s.kind[i] == lab::Kind::None) continue;
    char name[16];
    int used = 0;
    for (const char *p = s.names[i]; *p && used < 12; p++) {
      const unsigned char c = static_cast<unsigned char>(*p);
      if (c >= 32 && c < 127) name[used++] = *p;
    }
    name[used] = '\0';
    char line[lab::kOledColumns + 1];
    snprintf(line, sizeof(line), "%-12s %-3s %s", used ? name : "Device", s.on[i] ? "ON" : "off",
             s.manual[i] ? "man" : "auto");
    text(0, 13 + i * 10, line);
  }
}

void draw(uint32_t now) {
  static uint32_t lastWake = 0;
  if (!oledReady) return;
  Wire.beginTransmission(OLED_ADDRESS);
  if (Wire.endTransmission() != 0) {
    lastWake = 0;  // wake it as soon as it is back
    return;
  }
  if (lastWake == 0 || now - lastWake >= 3000) {
    if (!wake()) return;
    lastWake = now;
  }
  const Status s = controllerSnapshot();
  oled.clearDisplay();
  // An alarm always shows on the first page.
  if (page == 1 && s.safety == lab::SafetyState::Normal) {
    drawDevices(s);
  } else {
    drawStatus(s);
  }
  show();
}

void panelTask(void *) {
  bool luxReady = lightMeter.begin(BH1750::CONTINUOUS_HIGH_RES_MODE, 0x23, &Wire);
  oledReady = oled.begin(SSD1306_SWITCHCAPVCC, OLED_ADDRESS, true, false);
  Serial.printf("BH1750 %s, OLED %s\n", luxReady ? "ready" : "not found",
                oledReady ? "ready" : "not ready");
  uint32_t lastLux = millis() - 2000;
  for (;;) {
    const uint32_t now = millis();
    if (now - lastLux >= 2000) {
      lastLux = now;
      if (!luxReady) luxReady = lightMeter.begin(BH1750::CONTINUOUS_HIGH_RES_MODE, 0x23, &Wire);
      const float lux = luxReady ? lightMeter.readLightLevel() : -1;
      if (lux < 0) luxReady = false;  // forgets its set-up after losing power
      controllerSetLux(lux);
    }
    draw(now);
    ulTaskNotifyTake(pdTRUE, pdMS_TO_TICKS(1000));  // sooner when a button is pressed
  }
}

}  // namespace

void panelButton(int index) {
  bool changed = true;
  switch (index) {
    case 0:
      page = (page + 1) % PAGE_COUNT;
      changed = false;
      break;
    case 1:
      if (!requestToggleCooling()) {
        lockedNoticeAt = millis() | 1;
        page = 0;
        changed = false;
      }
      break;
    case 2:
      requestAllAutomatic();
      break;
    case 3:
      requestCycleLights();
      break;
  }
  if (changed) page = 1;
  Serial.printf("Button %d pressed\n", index + 1);
  if (panelTaskHandle != nullptr) xTaskNotifyGive(panelTaskHandle);
}

void panelBegin() {
  Wire.begin(PIN_I2C_SDA, PIN_I2C_SCL);
  Wire.setTimeOut(50);
  xTaskCreatePinnedToCore(panelTask, "panel", 6144, nullptr, 1, &panelTaskHandle, 1);
}
