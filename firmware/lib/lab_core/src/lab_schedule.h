// Timetable times and the one schedule line that fits on the OLED.
#pragma once

#include <stdint.h>
#include <stdio.h>
#include <string.h>

namespace lab {

const int kMaxSessions = 36;
const int kOledColumns = 21;  // 128 pixels / 6 pixels per character

// One class or booking today, in minutes after midnight (UTC+8).
struct Session {
  char id[32];
  char title[32];
  int16_t start;
  int16_t end;
  bool booking;  // false: a class from the timetable
};

// Reads "10:00 AM", "2:30 pm" or "14:00". Returns -1 for anything else.
inline int minutesOf(const char *text) {
  if (text == nullptr) return -1;
  const char *p = text;
  while (*p == ' ') p++;
  int hour = 0, digits = 0;
  while (*p >= '0' && *p <= '9' && digits < 3) {
    hour = hour * 10 + (*p - '0');
    p++;
    digits++;
  }
  if (digits == 0 || digits > 2 || *p != ':') return -1;
  p++;
  if (p[0] < '0' || p[0] > '9' || p[1] < '0' || p[1] > '9') return -1;
  const int minute = (p[0] - '0') * 10 + (p[1] - '0');
  if (minute > 59) return -1;
  p += 2;
  while (*p == ' ') p++;
  if (*p != '\0') {
    const bool pm = *p == 'p' || *p == 'P';
    const bool am = *p == 'a' || *p == 'A';
    if ((!am && !pm) || (p[1] != 'm' && p[1] != 'M')) return -1;
    p += 2;
    while (*p == ' ') p++;
    if (*p != '\0' || hour < 1 || hour > 12) return -1;
    hour = hour % 12 + (pm ? 12 : 0);
  } else if (hour > 23) {
    return -1;
  }
  return hour * 60 + minute;
}

inline const Session *sessionNow(const Session *list, int count, int minute) {
  for (int i = 0; i < count; i++) {
    if (list[i].start <= minute && minute < list[i].end) return &list[i];
  }
  return nullptr;
}

inline const Session *sessionNext(const Session *list, int count, int minute) {
  const Session *next = nullptr;
  for (int i = 0; i < count; i++) {
    if (list[i].start > minute && (next == nullptr || list[i].start < next->start)) next = &list[i];
  }
  return next;
}

// "Free till 14:00", "Networks till 11:00", "BOOKED till 12:00" (so someone
// who walked in sees that the room is taken), "Free today". ASCII only and
// never wider than the screen. A negative minute means the clock is not set.
inline void scheduleLine(const Session *list, int count, int minute, char out[kOledColumns + 1]) {
  if (minute < 0) {
    snprintf(out, kOledColumns + 1, "No clock yet");
    return;
  }
  const Session *now = sessionNow(list, count, minute);
  if (now != nullptr && now->booking) {
    snprintf(out, kOledColumns + 1, "BOOKED till %02d:%02d", now->end / 60, now->end % 60);
    return;
  }
  if (now != nullptr) {
    char tail[24];
    snprintf(tail, sizeof(tail), " till %02d:%02d", now->end / 60, now->end % 60);
    char title[kOledColumns + 1];
    const int room = kOledColumns - static_cast<int>(strlen(tail));
    int used = 0;
    for (const char *p = now->title; *p != '\0' && used < room; p++) {
      const unsigned char c = static_cast<unsigned char>(*p);
      // The screen's font has no accents or Chinese.
      if (c >= 32 && c < 127) title[used++] = *p;
    }
    while (used > 0 && title[used - 1] == ' ') used--;
    title[used] = '\0';
    snprintf(out, kOledColumns + 1, "%s%s", used ? title : "Class", tail);
    return;
  }
  const Session *next = sessionNext(list, count, minute);
  if (next != nullptr) {
    snprintf(out, kOledColumns + 1, "Free till %02d:%02d", next->start / 60, next->start % 60);
  } else {
    snprintf(out, kOledColumns + 1, "Free today");
  }
}

}  // namespace lab
