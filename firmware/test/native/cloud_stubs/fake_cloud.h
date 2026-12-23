// Just enough of Wi-Fi and HTTP to run src/cloud.cpp against a fake Firestore.
#pragma once

#include "../stubs/fake_board.h"

#include <functional>
#include <stdlib.h>

class String {
 public:
  String(const char *v = "") : s_(v ? v : "") {}
  String(const std::string &v) : s_(v) {}
  explicit String(int v) : s_(std::to_string(v)) {}
  explicit String(long v) : s_(std::to_string(v)) {}
  String(float v, int places) {
    char text[32];
    snprintf(text, sizeof(text), "%.*f", places, v);
    s_ = text;
  }
  explicit String(unsigned long v) : s_(std::to_string(v)) {}
  const char *c_str() const { return s_.c_str(); }
  size_t length() const { return s_.size(); }
  bool isEmpty() const { return s_.empty(); }
  void reserve(size_t n) { s_.reserve(n); }
  bool concat(const char *v) {
    s_ += v;
    return true;
  }
  String substring(size_t from, size_t to) const {
    return String(from >= s_.size() ? std::string() : s_.substr(from, to - from));
  }
  char &operator[](size_t i) { return s_[i]; }
  String &operator+=(const String &v) {
    s_ += v.s_;
    return *this;
  }
  String &operator+=(char v) {
    s_ += v;
    return *this;
  }
  String &operator+=(const char *v) {
    s_ += v;
    return *this;
  }
  friend String operator+(const String &a, const String &b) { return String(a.s_ + b.s_); }
  friend String operator+(const String &a, const char *b) { return String(a.s_ + b); }
  friend String operator+(const char *a, const String &b) { return String(a + b.s_); }

 private:
  std::string s_;
};

#define ARDUINOJSON_ENABLE_ARDUINO_STRING 1

struct Sent {
  std::string method, url, body;
};
namespace fake {
extern std::vector<Sent> sent;
extern std::function<int(const Sent &, std::string *)> server;
extern bool online;
}  // namespace fake

struct FakePrinter {
  template <class... A>
  void printf(const char *, A...) {}
  template <class T>
  void println(const T &) {}
};
extern FakePrinter CloudSerial;
#define Serial CloudSerial

inline void delay(int ms) { fake::ms += ms; }

#define WL_CONNECTED 3
#define WIFI_STA 1
struct IPAddress {
  String toString() const { return String("192.168.0.9"); }
};
struct FakeWiFi {
  int status() { return fake::online ? WL_CONNECTED : 0; }
  IPAddress localIP() { return IPAddress(); }
  int RSSI() { return -50; }
  int RSSI(int) { return -50; }
  String SSID(int) { return String("x"); }
  int scanNetworks() { return 0; }
  void scanDelete() {}
  void mode(int) {}
  void setAutoReconnect(bool) {}
  void disconnect() {}
  void begin(const char *, const char *) {}
};
extern FakeWiFi WiFi;
inline void configTime(int, int, const char *, const char *) {}

struct WiFiClientSecure {
  void setInsecure() {}
  void setHandshakeTimeout(int) {}
};

class HTTPClient {
 public:
  void setConnectTimeout(int) {}
  void setTimeout(int) {}
  bool begin(WiFiClientSecure &, const String &url) {
    url_ = url.c_str();
    return true;
  }
  void addHeader(const char *, const String &) {}
  int sendRequest(const char *method, const String &body) {
    Sent s = {method, url_, body.c_str()};
    fake::sent.push_back(s);
    return fake::server(s, &response_);
  }
  String getString() { return String(response_); }
  void end() {}

 private:
  std::string url_, response_;
};
