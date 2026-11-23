# Product

<!-- impeccable:product-schema 1 -->

## Platform

android

## Users

- **Primary: the laboratory technician.** Opens the app on an Android phone several times a day for a quick glance: is the lab safe, is anything waiting on them, are the right devices on. Occasionally switches a light or the cooling by hand, and acknowledges alerts.
- **Administrator.** Sets thresholds, manages people and roles, registers newly wired devices. Opens the app less often, for longer sessions.
- **Lecturer (read-only).** Checks before a class whether the room is ready and looks at the timetable.
- **Students (not IT).** Glance at the app or the planned wall panel; must understand the lab's state without technical knowledge.
- **Evaluators.** The app is a Final Year Project and is demonstrated to a supervisor and examiners.

## Product Purpose

Smart Lab Administrator monitors one university teaching laboratory and automates its lighting and cooling. An ESP32-S3 board reads temperature/humidity (DHT11), light (BH1750), movement (PIR), presence (LD2410C mmWave radar), smoke/gas (MQ-2) and a camera (OV5640), uploads to Cloud Firestore, and switches outputs (LEDs as lights, a relay-driven fan standing in for air conditioning). Success: anyone who opens the app understands at a glance whether the lab is safe and in use, and staff can act on a problem in one or two taps.

## Positioning

Automation decided by the teaching timetable together with real occupancy (PIR for movement plus mmWave radar for people sitting still), with safety (smoke) always overriding everything. Presence is reported as in use / empty, never as an invented head count.

## Operating Context

- Phone checks in passing, often one-handed, between other tasks; the answer must come in the first screen.
- Every new confirmed alarm brings Home to the front as the danger page while the app is open.
- Live camera works only on the same Wi-Fi as the board; elsewhere the latest cloud photo (every 60 s) is shown with its time.
- Climate: Malaysia; 28-30 °C and ~80 % humidity are normal and must not look alarming. Only the board's smoke and 45 °C rules are danger.
- Demonstrated live on a phone and in Chrome during the FYP presentation.

## Capabilities and Constraints

- The specification is FYP_系统规格_v2.1.md; the data shapes are docs/data-contract.md.
- Flutter app (Android primary, web for testing/demo), Firebase Authentication + Cloud Firestore on the free Spark plan; images are stored in Firestore.
- The board decides every output and alarm. The app shows its state and sends requests.
- Roles: Administrator (everything), Technician (devices, alarms, timetable, equipment health), Lecturer and Student (view, book, report problems).
- Three pages: Home, Schedule, Settings.
- Written but not yet verified on the real board and database: everything new in v2.1.
- Not built yet (must not be presented as working): WhatsApp and email notifications, AI features, radar zones, lamp self-check.
- English UI only for now.

## Brand Commitments

- Product names in use: "Smart Lab Administrator" and "Lab Monitoring System" (to be unified).
- The university's colour is light blue (the user chose it for the previous design). Whether it stays is open for the redesign.
- Existing app logo: lib/widgets/app_logo.dart (house with a flask).

## Evidence on Hand

- Real live data from the hardware (readings, camera photos, alerts, timetable) once signed in.
- Gas test result: clean air 526-616 mV, butane peak 2,596 mV, alarm threshold 1,200 mV.
- No user testimonials, usage statistics or deployment beyond one demonstration lab; do not fabricate any.

## Product Principles

1. The first glance answers "is the lab safe and in use?" in plain words, before any number.
2. Only real danger is loud. Normal local conditions never look like a warning.
3. Plain language over sensor jargon: no mV, PIR or "safety stop" on the main path.
4. Every action names who did it; roles decide what a person can see and do.
5. Honest state: show when data is stale, demo, or not built, never fake it.

## Accessibility & Inclusion

Readable by older staff: body text 16 sp or more, touch targets 48 dp or more, status carried by words and icons, never by colour alone. Respect the phone's large-text setting.
