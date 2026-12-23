# Laboratory System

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
| **Schedule** | Weekly classes, CSV import and export, import from a photo (checked before saving), bookings of free times (over a daily limit an administrator approves; late, no-show, cancelling and urgent handover to a lecturer) |
| **Equipment health** | Problems found by the board or reported by people |
| **Settings** | People and roles, devices, waiting times, history and reports, demo mode |

Automation, first match wins: safety, manual, nobody came, class or booking,
someone is in, the room is empty. Before a class only the cooling starts
early; lights wait for someone to come in.

**Roles:** Administrator, Staff (lecturers and lab staff), Student. Only an
administrator creates profiles and operates the lab (devices, alarms,
timetable, semesters); Staff see everything and book; students see the lab
but not the camera or alerts. Everyone but an administrator has one booking
at a time. When an administrator cancels a booking, the board emails and
WhatsApps that person, and the app tells them once.

**Semesters:** each semester has its own dates and its own weekly classes;
the day decides which semester's classes count, on the board too.

## Not built yet

The AI smoke check (A1), the lamp self-check and learned anomaly detection
(A4). Radar zones were left out (future work).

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

Three files are not in the repository, on purpose:

- `lib/firebase_options.dart`: run `flutterfire configure` and choose the
  project.
- `firmware/include/secrets.h`: copy `firmware/include/secrets.example.h` and
  fill it in. Never commit it.
- `app_secrets.json`: copy `app_secrets.example.json` and put in a Groq key
  made only for this app (console.groq.com). Import from photo needs it;
  without it the app says photo import is not set up. Build with
  `flutter build apk --dart-define-from-file=app_secrets.json`. The key ends
  up inside the APK, so keep it on the free plan and replace it if it leaks.

AI with Groq (`openai/gpt-oss-120b`): import a timetable from a photo (A6),
"Draft with AI" on a checked alarm's report (A2), and closed days from a
photo. The program works out every time and number; AI only puts them into
words, and people see and can change what it wrote.

Import from photo: the phone reads the text (Google ML Kit, offline), and
only that text goes to Groq, which arranges it into classes. The picture
itself never leaves the phone. It works in the Android app, not on the web.

The board's program is in `firmware/` (PlatformIO, board
`freenove_esp32_s3_wroom`). Open that folder in VS Code to build and upload
it, or run `pio run` and `pio run -t upload` inside it. Its tests run on Windows with Visual Studio:
`firmware\test\native\run_tests.bat`, after one `pio run` has downloaded
the libraries.

The database rules have their own tests in `rules-test/`, run on the
Firestore emulator (project `demo-laboratory`, never the real database). They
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
