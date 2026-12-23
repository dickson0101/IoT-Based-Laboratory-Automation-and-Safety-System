#pragma once

#include <Arduino.h>

void cameraBegin();
// Switches the camera off once nobody is watching.
void cameraService();

// A photo as base64 in PSRAM; the caller frees `base64`.
struct Photo {
  char *base64;
  int width;
  int height;
  time_t takenAt;
};
// `evenIfWatched`: an alarm photo interrupts the live view.
bool cameraTakePhoto(bool evenIfWatched, Photo *out);
