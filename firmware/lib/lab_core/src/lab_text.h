// Text from the app, copied into the board's fixed-size fields.
#pragma once

#include <stddef.h>
#include <string.h>

namespace lab {

// Cuts between characters, never inside one: Firestore refuses broken UTF-8,
// and a refused alarm would be retried for ever.
inline void copyText(char *to, const char *from, size_t size) {
  if (size == 0) return;
  if (from == nullptr) from = "";
  size_t n = strlen(from);
  if (n >= size) {
    n = size - 1;
    while (n > 0 && (static_cast<unsigned char>(from[n]) & 0xC0) == 0x80) n--;
  }
  memmove(to, from, n);
  memset(to + n, 0, size - n);
}

}  // namespace lab
