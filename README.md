# Lab Monitoring System

**IoT-Based Laboratory Automation and Safety System**: a Flutter app and an
ESP32-S3 board that monitor and automate one university teaching laboratory.

The board decides every alarm and every output, with or without internet. The
app shows what the board reports, sends requests, and handles alarms.

> **Status:** version 2.1 is written and tested on a computer (automated tests
> with stand-ins for the sensors and the database). It has not yet been
> verified on the board, on a phone, or against the real database.

## What it does

| Area | What it does |
|---|---|
| **Home** | Safe, needs a look, or danger; now and next; devices; readings |
| **Alarms** | Possible, confirmed, recovered, then a room check with a reason |
| **Schedule** | Weekly classes, CSV import and export, bookings of free times (over a daily limit an administrator approves; late, no-show, cancelling and urgent handover to a lecturer) |
| **Equipment health** | Problems found by the board or reported by people |
| **Settings** | People and roles, devices, waiting times, history and reports, demo mode |

Automation, first match wins: safety, manual, nobody came, class or booking,
someone is in, the room is empty. Before a class only the cooling starts
early; lights wait for someone to come in.

**Roles:** Administrator, Technician, Lecturer, Student. Only an administrator
creates profiles.

## Not built yet

WhatsApp and email notifications, AI features, radar zones and the lamp
self-check.

## Getting started

```bash
flutter pub get
flutter test
flutter run
```

The app needs a Firebase account with a profile in `users/{uid}`. A layout
preview without Firebase, on clearly separate example data:

```bash
flutter run -d chrome -t tool/preview_main.dart
```

## On a new computer

Two files are not in the repository, on purpose:

- `lib/firebase_options.dart`: run `flutterfire configure` and choose the
  project.
- `firmware/include/secrets.h`: copy `firmware/include/secrets.example.h` and
  fill it in. Never commit it.

The board's program is in `firmware/` (PlatformIO, board
`freenove_esp32_s3_wroom`). Its tests run on Windows with Visual Studio:
`firmware\test\native\run_tests.bat`, after one `pio run` has downloaded
the libraries.

The database rules have their own tests in `rules-test/`, run on the
Firestore emulator (project `demo-smartlab`, never the real database). They
need Node and Java 21: `cd rules-test`, `npm install` once, then `npm test`.

## Structure

```
lib/
  models/     What the board reports and what the database holds
  data/       The only code that talks to Firebase
  state/      What every screen reads
  screens/    Home, Schedule, Settings and their pages
  widgets/    Shared parts
test/         Unit, widget and layout tests
firmware/     The ESP32-S3 board
rules-test/   firestore.rules on the emulator
docs/data-contract.md   What the board and the app exchange
firestore.rules         Who may read and write what
```

`firestore.rules`, the board's program and the app change together: see
`docs/data-contract.md`.
