// Laboratory System board (spec v2.1).
//
//   controller  core 0, high priority  sensors, safety, automation, outputs
//   panel       core 1                 OLED and light sensor
//   cloud       core 1, this loop      Wi-Fi, Firestore, camera photos
//
// The decisions themselves are in lib/lab_core and are tested on a computer:
// test/native/run_tests.bat
#include <Arduino.h>

#include "camera.h"
#include "cloud.h"
#include "controller.h"
#include "panel.h"

// TLS and Firestore's JSON both run on this task.
SET_LOOP_TASK_STACK_SIZE(16 * 1024);

void setup() {
  outputsBegin();  // before anything slow: no relay pin left floating
  Serial.begin(115200);
  controllerBegin();
  panelBegin();
  cloudBegin();
  cameraBegin();  // after Wi-Fi: the live-view server needs the network stack
  Serial.println("Laboratory System board started");
}

void loop() {
  cloudService();
  cameraService();
  delay(100);
}
