// Pins, timings and limits. The alarm levels are in lib/lab_core (lab_safety.h).
#pragma once

#include <Arduino.h>

#define LAB_ID "lab-b03"
#define LAB_LABEL "LAB B-03"

// --- Sensors ----------------------------------------------------------------
const int PIN_DHT = 21;
// Still the LD2410C's OUT (HIGH = someone there) until the radar's TX wire is
// moved here (spec H2); zones come with that.
const int PIN_RADAR = 47;
// MQ-2 AO through a 1:1 divider, so the pin sees half of the real voltage.
const int PIN_MQ2 = 1;
const int PIN_I2C_SDA = 41;
const int PIN_I2C_SCL = 42;

// --- Outputs, by slot (the app only ever names a slot) ----------------------
const int OUTPUT_PINS[] = {
    39,  // slot 1: Main light
    38,  // slot 2: Front light
    2,   // slot 3: Rear light (the onboard LED shares this pin)
    40,  // slot 4: relay -> fan standing in for the air conditioner (HIGH = on)
    14,  // slot 5: spare (the PIR's old pin)
};

// --- Panel: buttons read HIGH while pressed ---------------------------------
const int BUTTON_PINS[] = {
    19,  // 1: next page
    20,  // 2: cooling on/off
    45,  // 3: back to automatic (do not hold it while the board starts)
    48,  // 4: lights: all -> front -> front + main -> off
};
const int BUTTON_COUNT = 4;

// --- Onboard OV5640 -----------------------------------------------------------
#define CAM_XCLK 15
#define CAM_SIOD 4
#define CAM_SIOC 5
#define CAM_Y2 11
#define CAM_Y3 9
#define CAM_Y4 8
#define CAM_Y5 10
#define CAM_Y6 12
#define CAM_Y7 18
#define CAM_Y8 17
#define CAM_Y9 16
#define CAM_VSYNC 6
#define CAM_HREF 7
#define CAM_PCLK 13

// --- Timings ----------------------------------------------------------------
const uint32_t SAFETY_EVERY_MS = 1000;
const uint32_t DHT_EVERY_MS = 2000;
const uint32_t WATCHDOG_SECONDS = 10;

// About 8,600 writes and 27,000 reads a day, inside Firestore's free
// 20,000 and 50,000. Changes are also sent straight away.
const uint32_t LIVE_EVERY_MS = 15000;
const uint32_t LIVE_SOONEST_MS = 2000;
const uint32_t HISTORY_EVERY_MS = 60000;
// The day's totals (dailyStats) are sampled once a minute and sent this often.
const uint32_t DAY_STATS_EVERY_MS = 10 * 60000;
const uint32_t PHOTO_EVERY_MS = 60000;
// During an alarm (and in demo mode) a new photo every 10 seconds, so the
// people away from the lab can look at the room as it is.
const uint32_t PHOTO_ALARM_EVERY_MS = 10000;
const uint32_t COMMANDS_EVERY_MS = 10000;
const uint32_t SCHEDULE_EVERY_MS = 300000;
const uint32_t RETRY_EVERY_MS = 10000;
const uint32_t TOKEN_LIFETIME_MS = 50UL * 60 * 1000;
const int32_t COMMAND_MAX_AGE_S = 120;

// Demo mode: every 15-minute wait of automation (empty room, nobody came,
// back to automatic after a press) becomes 5 seconds. It stays on until an
// administrator stops it or the board restarts. Safety has one shortcut: strong gas is High after 5 seconds, not
// 30. The levels themselves stay the same.
const uint32_t DEMO_HIGH_MS = 5000;
const uint32_t DEMO_WAIT_S = 5;
const uint32_t DEMO_VACANCY_S = 5;
// While demo mode is on the board reports and looks for requests every
// second, and checks sensor health every few seconds. Only then: all day it
// would use up the free daily Firestore quota (20,000 writes) in about five
// hours, after which not even an alarm could be uploaded. So demo mode must be
// stopped after the demonstration.
const uint32_t DEMO_EVERY_MS = 1000;
const uint32_t DEMO_HEALTH_EVERY_MS = 1000;
// In demo mode a sensor that stays quiet this long is reported in Equipment
// health (2 minutes otherwise), so a pulled wire shows within about 6
// seconds.
const uint32_t DEMO_SILENT_MS = 5000;

// Alarm messages (item 14): each message, each channel, at most this many
// tries, this far apart. Older alarms (after a restart) are not sent.
const int NOTIFY_TRIES = 3;
const uint32_t NOTIFY_RETRY_MS = 30000;
const uint32_t NOTIFY_MAX_AGE_S = 6 * 3600;
const int NOTIFY_MAX_TO = 10;  // recipients per channel
// Messages for one person (an administrator cancelled their booking): how
// often the board looks for new ones.
const uint32_t NOTICES_EVERY_MS = 30000;

const int32_t LAB_UTC_OFFSET_S = 8 * 3600;
const time_t CLOCK_IS_SET_AFTER = 1700000000;
