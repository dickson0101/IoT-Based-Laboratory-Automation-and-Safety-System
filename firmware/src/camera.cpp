#include "camera.h"

#include <esp_camera.h>
#include <esp_http_server.h>
#include <esp_log.h>
#include <freertos/semphr.h>
#include <mbedtls/base64.h>

#include "config.h"

namespace {

// The OV5640 runs very hot if it streams non-stop, so it is on only for a
// photo, or while the app's live view keeps asking for pictures.
const uint32_t LIVE_IDLE_MS = 10000;

SemaphoreHandle_t cameraLock;
bool cameraWorks = false;
bool cameraOn = false;
framesize_t frameSize = FRAMESIZE_VGA;
volatile uint32_t lastLiveRequest = 0;
httpd_handle_t server = nullptr;

bool watched() { return lastLiveRequest != 0 && millis() - lastLiveRequest < LIVE_IDLE_MS; }

void discardFrames(int count) {
  for (int i = 0; i < count; i++) {
    camera_fb_t *frame = esp_camera_fb_get();
    if (frame != nullptr) esp_camera_fb_return(frame);
  }
}

bool start() {
  camera_config_t config = {};
  config.ledc_channel = LEDC_CHANNEL_0;
  config.ledc_timer = LEDC_TIMER_0;
  config.pin_d0 = CAM_Y2;
  config.pin_d1 = CAM_Y3;
  config.pin_d2 = CAM_Y4;
  config.pin_d3 = CAM_Y5;
  config.pin_d4 = CAM_Y6;
  config.pin_d5 = CAM_Y7;
  config.pin_d6 = CAM_Y8;
  config.pin_d7 = CAM_Y9;
  config.pin_xclk = CAM_XCLK;
  config.pin_pclk = CAM_PCLK;
  config.pin_vsync = CAM_VSYNC;
  config.pin_href = CAM_HREF;
  config.pin_sccb_sda = CAM_SIOD;
  config.pin_sccb_scl = CAM_SIOC;
  config.pin_pwdn = -1;
  config.pin_reset = -1;
  config.xclk_freq_hz = 20000000;
  config.pixel_format = PIXFORMAT_JPEG;
  config.frame_size = FRAMESIZE_VGA;  // 20-40 KB, well under Firestore's 1 MB
  config.jpeg_quality = 12;
  config.fb_count = 2;
  config.fb_location = CAMERA_FB_IN_PSRAM;
  config.grab_mode = CAMERA_GRAB_LATEST;

  const esp_err_t error = esp_camera_init(&config);
  if (error != ESP_OK) {
    Serial.printf("Camera not started (error 0x%x)\n", error);
    return false;
  }
  sensor_t *sensor = esp_camera_sensor_get();
  if (sensor != nullptr) {
    // Mounted upside down.
    sensor->set_vflip(sensor, 1);
    sensor->set_hmirror(sensor, 1);
    // Pictures for a dim lab (the user's review, 2026-12-21): automatic
    // exposure and gain on, one step brighter. Gain is capped at 8x: at 32x
    // a closed, dark room turned to coloured noise and the lights could not
    // be told on or off. Low-light exposure is off, as it smeared movement.
    sensor->set_exposure_ctrl(sensor, 1);
    sensor->set_gain_ctrl(sensor, 1);
    sensor->set_aec2(sensor, 0);
    sensor->set_ae_level(sensor, 0);
    sensor->set_brightness(sensor, 1);
    sensor->set_gainceiling(sensor, GAINCEILING_8X);
    sensor->set_lenc(sensor, 1);
  }
  return true;
}

// These expect cameraLock to be held.
bool powerOn() {
  if (cameraOn) return true;
  if (!start()) return false;
  cameraOn = true;
  frameSize = FRAMESIZE_VGA;
  discardFrames(12);  // dark while the exposure settles: about half a second
  return true;
}

void powerOff() {
  if (!cameraOn) return;
  esp_camera_deinit();
  cameraOn = false;
}

void useSize(framesize_t size) {
  if (size == frameSize) return;
  sensor_t *sensor = esp_camera_sensor_get();
  if (sensor == nullptr) return;
  sensor->set_framesize(sensor, size);
  discardFrames(2);
  frameSize = size;
}

esp_err_t captureHandler(httpd_req_t *request) {
  lastLiveRequest = millis() | 1;
  if (xSemaphoreTake(cameraLock, pdMS_TO_TICKS(3000)) != pdTRUE) {
    httpd_resp_send_err(request, HTTPD_500_INTERNAL_SERVER_ERROR, "Camera busy");
    return ESP_FAIL;
  }
  camera_fb_t *frame = nullptr;
  if (powerOn()) {
    useSize(FRAMESIZE_QVGA);
    frame = esp_camera_fb_get();
  }
  esp_err_t result = ESP_FAIL;
  if (frame == nullptr) {
    httpd_resp_send_err(request, HTTPD_500_INTERNAL_SERVER_ERROR, "No picture");
  } else {
    httpd_resp_set_type(request, "image/jpeg");
    httpd_resp_set_hdr(request, "Access-Control-Allow-Origin", "*");
    httpd_resp_set_hdr(request, "Cache-Control", "no-store");
    result = httpd_resp_send(request, reinterpret_cast<const char *>(frame->buf), frame->len);
    esp_camera_fb_return(frame);
  }
  xSemaphoreGive(cameraLock);
  return result;
}

}  // namespace

void cameraBegin() {
  // The camera driver prints its errors from a task with only 2 KB of stack:
  // one lost picture during live view overflowed it and restarted the board
  // (2026-12-23, in the middle of an alarm). A lost picture is harmless.
  esp_log_level_set("cam_hal", ESP_LOG_NONE);
  cameraLock = xSemaphoreCreateMutex();
  cameraWorks = start();
  if (!cameraWorks) return;
  esp_camera_deinit();

  httpd_config_t config = HTTPD_DEFAULT_CONFIG();
  config.server_port = 80;
  if (httpd_start(&server, &config) != ESP_OK) {
    Serial.println("Live camera server not started");
    return;
  }
  httpd_uri_t capture = {};
  capture.uri = "/capture";
  capture.method = HTTP_GET;
  capture.handler = captureHandler;
  httpd_register_uri_handler(server, &capture);
  Serial.println("Camera ready");
}

void cameraService() {
  if (!cameraWorks || !cameraOn || watched()) return;
  if (xSemaphoreTake(cameraLock, 0) != pdTRUE) return;
  if (!watched()) powerOff();
  xSemaphoreGive(cameraLock);
}

bool cameraTakePhoto(bool evenIfWatched, Photo *out) {
  out->base64 = nullptr;
  if (!cameraWorks || (watched() && !evenIfWatched)) return false;
  if (xSemaphoreTake(cameraLock, pdMS_TO_TICKS(3000)) != pdTRUE) return false;
  if (powerOn()) {
    useSize(FRAMESIZE_VGA);
    camera_fb_t *frame = esp_camera_fb_get();
    if (frame != nullptr) {
      size_t length = 0;
      mbedtls_base64_encode(nullptr, 0, &length, frame->buf, frame->len);
      unsigned char *encoded = static_cast<unsigned char *>(ps_malloc(length + 1));
      if (encoded != nullptr &&
          mbedtls_base64_encode(encoded, length + 1, &length, frame->buf, frame->len) == 0) {
        encoded[length] = '\0';
        out->base64 = reinterpret_cast<char *>(encoded);
        out->width = frame->width;
        out->height = frame->height;
        out->takenAt = time(nullptr);
      } else {
        free(encoded);
      }
      esp_camera_fb_return(frame);
    }
  }
  if (!watched()) powerOff();
  xSemaphoreGive(cameraLock);
  return out->base64 != nullptr;
}
