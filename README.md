# Lab Monitoring System

**IoT-Based Laboratory Automation and Safety System** — a Flutter mobile app
for monitoring and automating a university teaching laboratory.

The app watches one laboratory room (Engineering Lab B-03) through an
**ESP32-S3** controller with temperature/humidity, smoke, light, occupancy
(PIR) sensors and a camera. It answers one question first — *is the lab safe
right now?* — then lets staff check the camera, acknowledge alerts, and see or
override what the automation is doing.

> **Status:** UI prototype in demo mode. All readings come from mock data in
> `lib/data/mock_data.dart`; there is no backend or hardware connection yet.

---

## What makes this system different

### 1. Explainable automation
Lighting and cooling are switched by a **decision engine** that asks rules in a
fixed order, and the first rule that applies decides:

| Order | Rule | Example |
|---|---|---|
| 1 | Safety | Smoke detected → automatic control pauses |
| 2 | Manual | A person switched it by hand → the engine leaves it alone |
| 3 | Timetable | A class is in progress or about to start |
| 4 | Occupancy | Someone is in the room |
| 5 | Vacancy | The room has been empty past the timeout → switch off |

Every device on the Control page shows which rule is in charge
(e.g. *Auto: Timetable*), and tapping ⓘ shows the full reason. The system
never switches something without being able to say why.

### 2. Accessibility-first design
Designed so that any staff member — including older users — can read the
state of the lab at a glance:

- **One-glance verdict:** the dashboard opens with a large status block —
  *All safe* (green), *Check needed* (amber) or *Danger* (red) — using an icon
  and words as well as colour.
- **Readable type:** body text 16 px and up, nothing below 13 px, and the
  phone's large-text setting is honoured up to 1.6×.
- **High contrast:** light mode by default; a layered slate dark mode is one
  tap away (sun/moon button on the dashboard).
- **Short text, large targets:** buttons at least 48 px tall; explanations sit
  behind *Details* instead of crowding the screen.

### 3. A complete smoke-alarm lifecycle
Smoke detection → a full-screen alert interrupts whatever is open → *Check
camera* to confirm it is real → *Acknowledge* (records who is handling it) →
*Reset alarm* after inspection, which resolves the alert and resumes
automation. The smoke reading, the alert list, the comfort score and the
automation always agree.

---

## Features

| Area | What it does |
|---|---|
| **Dashboard** | Safety verdict, alerts needing action, room comfort score (0–100), live readings with hourly trends, today's temperature chart |
| **Cameras** | Camera status and coverage; verify an alert against the camera before acting |
| **Control** | Automatic/manual mode, lighting and cooling switches, cooling set-point, the rule behind each device |
| **Alerts** | Filter by *Needs action* / *Handled*; acknowledge one or all; who handled each alert |
| **Profile** | Account and role, laboratory information, timetable, people, history and logs, diagnostics, threshold and notification settings |

**Roles:** *Administrator* (full control), *Technician* (acknowledges alerts,
views every reading), *Viewer* (read-only).

---

## Getting started

Requires Dart `^3.13.0` (see `pubspec.yaml`); developed and tested with
Flutter 3.47.

```bash
flutter pub get
flutter run
```

Sign in with the pre-filled demo account. The demo opens with a smoke alert
already raised so the alert flow can be shown straight away; use **Control →
Reset alarm** to return the room to normal.

### Tests

```bash
flutter test
```

90 tests cover the decision engine, the shared lab state, widget behaviour,
and layout overflow at 360 × 800 and 412 × 915 screen sizes.

---

## Project structure

```
lib/
├── main.dart              App entry, theme mode, text-scale limits
├── theme/app_theme.dart   Colours (light + dark), type scale, component themes
├── state/lab_state.dart   Shared app state (alerts, readings, devices, settings)
├── logic/
│   ├── decision_engine.dart    The ordered automation rules
│   └── environment_score.dart  Room comfort score
├── models/                Data types (alerts, sensors, equipment, users, faults)
├── data/mock_data.dart    Demo data standing in for the ESP32 and backend
├── screens/               17 screens (dashboard, cameras, control, alerts, ...)
└── widgets/               Reusable UI parts (status cards, charts, logo, ...)
test/                      Unit, widget and layout tests
docs/                      Use-case diagram (draw.io)
```

---

## Roadmap

- [ ] **Predictive early warning** — estimate from the recent temperature
      trend when a threshold will be crossed, warn before it happens, and
      start cooling early.
- [ ] **Data layer** — a repository interface so screens stop reading mock
      data directly, with a mock and a live (ESP32 / Firebase) implementation.
- [ ] **Split the shared state** so a new sensor reading does not rebuild
      every screen.
- [ ] **Save settings** (theme, thresholds, timetable) between launches.
- [ ] **Connect the hardware** — live readings, camera stream and device
      control from the ESP32-S3.
