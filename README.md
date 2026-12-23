# Laboratory System

**IoT-Based Laboratory Automation and Safety System**: a Flutter app and an
ESP32-S3 board that monitor and automate one university teaching laboratory.

The board decides every alarm and every output, with or without internet. The
app shows what the board reports, sends requests, and handles alarms.

This repository holds both parts: the app in `lib/` and the program of the
ESP32-S3 board in `firmware/`.

## What it does

| Area | What it does |
|---|---|
| **Home** | Shows if the lab is safe, the live sensor readings, and the lights and cooling |
| **Camera** | Photo of the room, and live view on the lab Wi-Fi |
| **Alerts** | Gas and heat alarms, who handled them, and a report for each one |
| **Schedule** | Weekly classes, bookings of free times, import from a photo, Excel or CSV, and export |
| **Equipment health** | Problems found by the board or reported by people, until they are repaired |
| **Settings** | People and roles, semesters, closed days, devices, alarm levels, notifications, history and reports, demo mode |

### Hardware

ESP32-S3 with camera, DHT11 (temperature and humidity), MQ-2 (gas and smoke),
LD2410C radar (people in the room), an OLED screen, four buttons, three
lights, and a relay with a fan that stands in for the air conditioner.

### Gas and heat alarms

| Level | When | What happens |
|---|---|---|
| **Low** | Gas above the Low level for 5 seconds | Shown in the app |
| **Medium** | Gas above the Medium level for 5 seconds | Technicians are told in the app |
| **High** | Gas above the High level for 30 seconds, the room is too hot, a technician raises it, or a Medium is left for 10 minutes | Everybody is told in the app, and the chosen people by email and WhatsApp |

Low and Medium close by themselves when the air is normal again. High stays
until a technician closes it. An administrator sets the High level; Medium is
300 mV below it and Low is 500 mV below it.

### Automatic lights and cooling

The first rule that fits decides: safety, a person's own choice, a class or
booking nobody came to, a class or booking, someone in the room, an empty room.

- Cooling runs only for classes and bookings, and starts shortly before them.
- Lights wait until someone comes in.
- When the room stays empty for the waiting time (15 minutes unless it is
  changed), the lights and cooling go off, also during a class.

### Roles

| Role | What this person can do |
|---|---|
| **Administrator** | Manages devices, classes, bookings, people and settings |
| **Technician** | Handles alarms and repairs equipment; sees the lab and camera |
| **Lecturer** | Sees the lab and camera, books it, reports problems, cancels their own classes |
| **Student** | Sees the lab, books it and reports problems |

### AI

AI (Groq) helps to read a timetable, a name list or closed days from a photo,
to draft the report of an alarm, and to suggest alarm levels from past
readings. For a photo, the phone reads the text
offline (Google ML Kit) and sends only that text to Groq. The picture stays on
the phone. People check and can change the result before it is saved. The board
decides every alarm without AI.

## Getting started

```bash
flutter pub get
flutter test
flutter run
```

The app needs a Firebase project and an account with a profile in
`users/{uid}`. To see the pages without Firebase, on example data:

```bash
flutter run -d chrome -t tool/preview_main.dart
```

## On a new computer

These files hold keys or passwords, so they are not in the repository:

- `lib/firebase_options.dart` and `android/app/google-services.json`: run
  `flutterfire configure` and choose the project.
- `firmware/include/secrets.h`: copy `firmware/include/secrets.example.h` and
  fill in the Wi-Fi, Firebase and notification settings.
- `app_secrets.json`: copy `app_secrets.example.json` and put in a Groq key.
  Without it, the app works but the AI parts are off.

Build the Android app:

```bash
flutter build apk --dart-define-from-file=app_secrets.json
```

The Groq key ends up inside the APK, so use a key made only for this app.

## The board

The program is in `firmware/` (PlatformIO, board `freenove_esp32_s3_wroom`).
Open that folder in VS Code, or run these commands inside it:

```bash
pio run
pio run -t upload
```

## Tests

| Tests | How to run them |
|---|---|
| App | `flutter test` |
| Board rules, on Windows with Visual Studio | `firmware\test\native\run_tests.bat`, after one `pio run` |
| Database rules, with Node and Java 21 | `cd rules-test`, `npm install` once, then `npm test` |

## Structure

```
lib/
  models/     What the board reports and what the database holds
  data/       The code that talks to Firebase and other services
  logic/      Rules and calculations, without screens
  state/      What every screen reads
  screens/    The pages
  widgets/    Shared parts of the pages
  theme/      Colours and text styles
test/         Unit, widget and layout tests
firmware/     The program of the ESP32-S3 board
rules-test/   Tests of the database rules
docs/data-contract.md   What the board and the app exchange
firestore.rules         Who may read and write what
```

`firestore.rules`, the board's program and the app change together: see
`docs/data-contract.md`.

## Future work

Radar zones, an AI check of the camera photo for smoke, and a check that each
light really came on.
