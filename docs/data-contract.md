# Data contract v2.1

The one description of what the board and the app exchange. Change it here, in
`firestore.rules`, in the firmware's `cloud` files and in `lib/data` together.

All paths are under `labs/lab-b03/` unless they start with `/`.

## Who decides

The board decides every output and every alarm. The app never works out an
output; it shows what `status/live` says and sends requests.

## Time

- `occurredAt`, `...At` written by the board: when it happened, by the board's clock (UTC).
- `receivedAt`, `updatedAt`: the server's clock.
- Days and minutes in the timetable and bookings: UTC+8.
- The app calls the board offline when `updatedAt` is over 60 s old (20 s in
  demo mode, except during an alarm). Stale data
  is shown with its date and never triggers anything.

## `status/live` (board, every 15 s and on every change)

| Field | Type | Meaning |
|---|---|---|
| `schema` | int | 2 |
| `temperatureC`, `humidityPercent` | number or null | null: the read failed |
| `smokeMilliVolts` | int | median of the last 5 |
| `radarPresent`, `occupied` | bool | `occupied` is the radar alone since 2026-12-04 |
| `safety` | map | `state` (normal, suspected, confirmed, clear, paused), `level` (none, low, medium, high), `warmingUp` (3 minutes at least, until the gas reading settles; 30 at most), `fault`, `causes` (list of smoke, heat), `canCheck` (a technician may close the alarm), `canRaise` (a technician may raise it to High), `eventId`, `baselineMv` (the room's learnt normal gas reading; absent until known); while paused also `pausedBy` |
| `slots` | map | `"1"`..`"5"`: `{on, mode (auto, manual), reason, kind (light, cooling, none)}` |
| `demo` | map | `active`; while active also `minute` (the pretended time of day, or -1). It stays on until it is stopped or the board restarts |
| `lastCommands` | map | the last request handled: `{<key>: {id, accepted}}` |
| `cameraUrl`, `wifiRssi` | | |
| `occurredAt`, `updatedAt` | timestamp | |

`reason`: safety, manual, noShow, timetable, occupancy, vacancy, waiting, noClass, unused.

Cooling follows classes and bookings only (2026-11-27): with nothing booked
it stays off, reason `noClass`, even when someone is in. Lights still follow
people.

## `readings/{id}` (board, every 60 s; create only)

`temperatureC`, `humidityPercent`, `smokeMilliVolts`,
`radarPresent`, `outputs` (slot to bool), `recordedAt`, `receivedAt`, and
`demo: true` for records made in demo mode.

Since 2026-12-22 a record also carries every second since the record before,
in one write (a write each second would pass the free 20,000 a day):

| Field | Value |
|---|---|
| `secondsFrom` | the first second, UTC seconds |
| `temperatureSeconds`, `humiditySeconds`, `smokeSeconds` | one value a second, with commas between; empty where nothing was measured (gas: while warming up) |
| `presentSeconds` | one character a second: `1` someone, `0` nobody, `-` not measured |
| `temperatureMaxC`, `smokeMaxMilliVolts` | the highest of those seconds |

Usually 60 seconds, at most 180: the board keeps no more when a write fails.
Temperature and humidity are measured every two seconds, so each shows twice.
`dailyStats` uses the highest seconds for `tempMax` and `smokeMax`.

`recordedAt` is the occurred-at time here: it keeps the name older records and
History's query use.

## `control/commands` (staff, merged field by field; board reads every 10 s)

| Field | Value |
|---|---|
| `slot1`..`slot5` | `{id, mode (auto, manual), on, by, at}` |
| `allAuto` | `{id, by, at}` |
| `roomCheck` | technician only: `{id, eventId, outcome (real, false, test), by, byName, at}`; `how` (camera, person) optional, no longer sent |
| `demo` | administrator only: `{id, on, minute (0..1439, or -1 for the real time), by, at}` |
| `raiseHigh` | technician only: `{id, eventId, by, byName, at}`; `how` optional, no longer sent |

`id` is new for every request. `by` is the sender's uid and `byName` their
profile name; the rules check both. `at` is the server
time. The board handles each id once, ignores requests over 120 s old (so a
restart replays nothing), and checks every request itself.

`control/outputs` is retired: nobody writes it and the board does not read it.

## `alerts/{eventId}` (board creates and advances; a technician acknowledges)

| Field | Writer | Value |
|---|---|---|
| `schema` | board, fixed | 2 |
| `category` | board, fixed | safety, temperature, connectivity |
| `title`, `occurredAt`, `receivedAt`, `smokeMilliVolts`, `temperatureC` | board, fixed | at the start of the event |
| `stage` | board | suspected, confirmed, clear, dismissed, checked, fault, recovered |
| `causes`, `confirmedAt`, `clearedAt`, `closedAt` | board | |
| `demo` | board, fixed | true for an event that began in demo mode |
| `level` | board | low, medium, high; absent for a sensor fault |
| `raisedBy` | board, from an accepted `raiseHigh` | the technician who found a real problem |
| `outcome`, `checkedBy`, `checkedHow` | board, from an accepted room check | real, false, test; camera or person |
| `acknowledged`, `acknowledgedBy`, `acknowledgedById`, `acknowledgedAt` | technician, once | |
| `report` | staff | |
| `notify` | board | `{email, whatsapp}`: "accepted" or "failed", what the service answered the board (never "delivered") |

Records without `schema` predate v2.1. They are history only and never raise
or block an alarm.

## `devices/{id}` (administrator)

`name`, `kind` (light, cooling), `zone`, `slot` (1..5).

## `settings/lab` (administrator)

`name`, `building`, `roomNumber`, `vacancyMinutes`, `preparationMinutes`,
`openFromMinute`, `openToMinute`, `bookingLimitMinutes` (per person per
booked day without approval; 120 if absent, 0 for no limit).

`preparationMinutes` is for cooling only: lights wait for someone to be in
(O4).

`smokeAlarmMv` (900..4000, default 1200) and `heatAlarmC` (30..50, default
45): the High gas level and too hot, set by an administrator. The rules
refuse values outside these limits and the board clamps whatever it reads to
them, so no setting can switch an alarm off. Medium starts 300 mV below High
and Low 500 mV below it; the air is normal again at or under Low. A hot room
has cleared 5 °C below its level. The board keeps them through a restart.

`gasRiseMv` (100..1000, added 2026-12-04) is no longer used since 2026-12-22;
the app writes it back as it was.

Since 2026-12-04 the field names keep `smoke` (old records and History
read them) but everything people read says gas: the board's alert titles
are `Gas detected` and `Gas sensor fault`, its WhatsApp/email text `Gas
alarm`. Older alerts keep `Smoke detected`. The light sensor (BH1750) and
the PIR are gone: no `lightLux` or `pirMotion` is written any more, and
`dailyStats` has no `lightSum`/`lightCount`.

## `timetable/week` (staff)

`entries`: list of `{day (0 = Monday), id, subject, start, end, lecturer, room, group, enrolled}`.

## `bookings/{date}_{slot}` (approved bookings only)

One document per half hour, created in one transaction with its record, so
two bookings cannot overlap.

`date` ("2026-11-22"), `slot` (0..47), `bookingId` (letters, digits and
hyphens, at most 28: the attendance ids are built from it), `purpose`, `byId`,
`byName`, `createdAt`, and `approvedBy` when an administrator wrote it for
somebody.

- A person creates their own up to the daily limit, at most 14 days ahead,
  only half hours still to come, with their `bookingUsage`.
- An administrator creates without a limit, and for other people when
  approving or giving to a lecturer (then with `approvedBy`).
- It is written over only by an administrator, or by a person when it was
  released: `attendance/{date}_{bookingId}` says `notArrived`, there is no
  `..._arrived`, and 30 minutes have passed since that record's `start`. The
  app also waits while the board is offline or sees someone in.
- It is deleted by an administrator, or by its person before it starts.

The board reads only this collection.

## `bookingRecords/{bookingId}`

`date`, `start`, `end`, `purpose`, `byId`, `byName`, `createdAt`: as booked,
never changed. `changes` is only added to: `{kind (cancelled, moved, split),
start, end, byName, reason, toName}`. `excusedBy`, `excusedAt`: an
administrator.

`start` and `end` of a change are the minutes it took out of the booking.
After a partial handover the rest is a new booking (`split`) with a record of
its own.

Staff read everybody's; anyone else their own. From these and `attendance`
the app works out Late and No-show, and whether someone needs approval: 3
no-shows that are not excused, within 30 days, mean 14 days of approval. The
rules cannot count, so only the app checks that last part.

## `bookingUsage/{date}_{uid}`

`date`, `byId`, `slots` (the half hours that person has on that date). Exists
because rules cannot add up documents: a person can grow their own list only
up to the limit, and take off only half hours that are no longer booked, so a
missed booking still counts. Approving and handing over add to it. The board
does not read it.

## `bookingRequests/{bookingId}`

`date`, `start`, `end` (minutes), `purpose`, `byId`, `byName`, `status`
(waiting, approved, declined), `createdAt`, `decidedBy`, `decidedAt`.

`createdAt` is the server's time and sets the priority: for overlapping
times the earliest waiting request is approved or declined first. The app
checks that order; the rules cannot.

For bookings over the limit. A request holds no time and the board does not
read it. Approving creates the booking and updates the request in one
transaction.

## `attendance/{date}_{sessionId}` (retired 2026-12-02: no longer written; the rules refuse it)

`date`, `sessionId`, `title`, `start`, `end`, `result`, `receivedAt`.

| `result` | Written | Id |
|---|---|---|
| `noShow` | a class: nobody in the first 15 minutes. Final | `{date}_{sessionId}` |
| `notArrived` | a booking: the same, but not final | `{date}_{bookingId}` |
| `arrived` | a booking: someone came after 15 minutes | `{date}_{bookingId}_arrived` |

`arrived` on its own means nothing (the board also writes it after a restart
in the middle of a booking). With `notArrived` it means Late. `notArrived`
alone becomes a No-show when the booking ends or is taken.

In demo mode the id starts with `demo-` and `demo` is true: not counted.

## `health/{id}`

- Person: `source` "user", `location`, `note`, `byId`, `byName`, `status` "open", `createdAt`.
- Board: `source` "system", `location`, `note`, `status` "open", `createdAt`.
  Id `sys-{problem}-{date}`: one record per problem per day.
- An optional picture is `health/{id}/photo/main` `{png, byId}`, at most 700 KB.
- Staff change only `status` (to fixed), `fixedBy` (their own name), `fixedAt`.
- The board closes a record of its own (`source` "system") the same way once
  the sensor works again, with `fixedBy` "the board, when the sensor worked
  again". It keeps the record as history. A record from before a restart is
  not known to the board and stays open for a person.
- In demo mode the board reports a quiet sensor after 8 seconds (2 minutes
  otherwise), as `demo-sys-{problem}-{date}-{hhmm}` with `demo: true` and a
  note starting "Demo:".
- The board's keys are `dht`, `mq2-fault`, `mq2-high` and `mq2-stuck`.

## `private/notify` (administrator; read by administrators and the board)

Who receives alarm messages: `emailOn`, `whatsappOn` (bool), `emails` and
`phones` (lists of at most 5; phones as digits with the country code),
`updatedBy` (the administrator's name), `updatedAt` (server time).

The board sends (item 14): a confirmed smoke or heat alarm by email and
WhatsApp, a new sensor problem by email. Possible smoke
sends nothing; an offline board is told by an administrator's phone (below). Each alarm once per channel, at most 3 tries 30 seconds apart,
and only alarms from the last 6 hours (so a restart does not resend old
ones). Email goes through EmailJS (one message to all addresses), WhatsApp
through UltraMsg (one per number). The keys are in the board's
`secrets.h`, and in `private/senders`. The connection does not check certificates, as for Firestore
(a limitation noted in the report).

## `private/senders` (board; read by administrators and the board)

The keys of EmailJS and UltraMsg, written by the board once after each start:
`emailService`, `emailTemplate`, `emailPublic`, `emailPrivate`,
`whatsappInstance`, `whatsappToken`, `updatedAt`. They are not in the app.

## The board offline (`alerts/offline-{ms}`, administrator)

A board with no power or Wi-Fi cannot say so. The background watcher on an
administrator's phone (Notifications on) does it when `status/live` has had
nothing new for 60 s (20 s in demo mode, except during an alarm), after asking
the server, so a phone without internet reports nothing. `{ms}` is the last
`updatedAt`, so with several phones it is still written, and sent, once.
Fields: `schema` 2, `kind` "offline", `category` "connectivity", `title`,
`stage` ("fault", then "recovered" with `closedAt`), `occurredAt` (the last
upload), `receivedAt`, `demo`, `byId`, `notify` as for alarms. Everybody gets
a phone notification; email and WhatsApp go to the `private/notify` lists.

## `insights/{yyyy-mm-dd}` (retired 2026-12-03: today's note removed; the rules refuse writes)

Today's note on Home. The first staff member to open the app on a day
gathers the facts (yesterday's classes, bookings, no-shows, alarms and
equipment problems, minutes the board was online; today's classes and
bookings; open problems), Groq puts them into 2 to 4 sentences, and the app
saves `text` (1 to 1,200 characters), `createdAt` (server time), `byId`
(the writer's uid) and `model`. Only these four fields; never changed or
deleted. Everyone in the lab reads it. Demo records are left out of the
facts.

A2 (alarm report) adds no field: "Draft with AI" fills the existing
`report` box from the recorded times, which staff check before saving.

## `/users/{uid}`

`name`, `email`, `phone`, `role` (administrator, technician, viewer (Lecturer),
student, device). Only an administrator creates profiles and changes roles. An
account without a profile can read nothing.

## Not in yet

Radar zones, lamp self-check, AI, EmailJS and WhatsApp.

## Added 2026-11-29

- `timetable/week` entries may have `code` (the course code, e.g.
  "EEE3013"). The board shows the code on the OLED when there is one.
- `timetable/cancel-{date}` (staff): `date`, `ids` (the cancelled class ids,
  what the board reads), `classes` (`{id: {reason, by}}`), `updatedAt`.
  Since 2026-12-05 a lecturer changes only their own class: the write
  carries `proof` (`{semester, entry}`, the class exactly as
  `semesters/{semester}.entries` keeps it); the rules check that entry is
  stored there, its `lecturer` is the writer's name (case and spaces
  ignored), only that class changes, `ids` matches `classes`, and `by` is
  the writer. Technicians and students cancel none; administrators any. The
  board leaves those classes out of that day only: no early cooling, no
  "nobody came".
- `settings/lab` may have `semesterFrom` and `semesterTo` ("2026-09-01", or
  null). Outside them the weekly classes do not happen: the board passes an
  empty week, and the app shows no classes and lets the time be booked.
- `camera/alarm` (board): the photo taken when an alarm began, with
  `eventId`, and `jpeg`, `width`, `height`, `capturedAt`.
- `private/notify` also has `people` (`{uid: {email, whatsapp}}`): who the
  administrator ticked. `emails` and `phones` (at most 10 each) are what the
  board reads. Students are never on it.
- `insights/{date}` may have `stats` (classes and bookings that day, alarms
  and no-shows the day before, problems open, minutes the board was online
  the day before). History can download every note as CSV or Excel.

## Added 2026-11-30

- `dailyStats/{yyyy-mm-dd}` (board): `date`, `minutes` (minutes the board
  was on), `occupiedMinutes`, `lightMinutes`, `coolingMinutes`, `alarms`
  (real alarms that began that day, not demos), `tempSum`/`tempCount`,
  `humiditySum`/`humidityCount`, `lightSum`/`lightCount`, `tempMax`,
  `tempMin`, `smokeMax`, `updatedAt`. Sampled once a minute; sent every 10
  minutes as increments (and maximum / minimum), so a restart loses nothing
  sent and nothing is counted twice. Staff and lecturers read it; the Report
  page reads one document a day (a year is 365 reads).
- Students cannot read `camera/*` any more.

## Changed 2026-12-01 (v2.3)

- **Roles.** Lecturers are stored as `viewer`. Since 2026-12-05
  `technician` is a role of its own again: technicians (and administrators)
  mark problems fixed and add the after photo; lecturers and students only
  report. Profiles can be `administrator`, `viewer`, `technician`,
  `student` or `device`.
  Staff see the lab, the camera, the alert history and the Report, book and
  report problems. Only an administrator operates the lab: lights and
  cooling, alarms (acknowledge, report, room check), equipment health, the
  timetable and class cancellations. Staff may still write today's note.
- **Semesters.** `semesters/{id}` (administrator; everyone reads): `name`
  (1 to 40 characters), `from` and `to` ("2026-09-01", both included, `from`
  not after `to`), `entries` (at most 60, as `timetable/week` had them),
  `updatedAt` (server time). Each day takes the classes of the semester that
  covers it; between semesters there are none. The app refuses semesters
  that overlap. The board asks for the semester whose `to` is today or later,
  earliest first, and uses it when its `from` has come. `timetable/week` and
  the semester fields of `settings/lab` are no longer read: the first
  administrator to open v2.3 copies them into "Semester 1" once.
  `timetable/cancel-{date}` is unchanged.
- **Bookings.** One booking at a time for anyone but an administrator: a
  new one only once the last has ended or been cancelled (a request still
  waiting counts). The app checks this; the rules still keep the daily limit.
  "Give to a lecturer" is gone (old `moved` changes still show).
- **`outbox/{id}`** (administrator creates; administrators and the board
  read): a message for one person, written in the same step as cancelling
  their booking. `kind` "bookingCancelled", `toEmail` (at most 63
  characters), `toPhone` (digits only, at most 15), at least one of them;
  `subject` (1 to 79), `text` (1 to 300), `byId` (the administrator),
  `status` "waiting", `createdAt` (server time). The board looks every 30
  seconds, sends it by EmailJS and UltraMsg to that person only, and writes
  back `status` ("sent", "failed", or "skipped" when it has no keys or no
  address), `email` / `whatsapp` ("accepted" or "failed") and `sentAt`. The
  student also sees a pop-up the next time they open the app.
- **Closing check removed.** The board no longer holds the lights, takes
  the closing photo or asks Groq; `camera/closing` is no longer written and
  the Camera page no longer shows it. Old `ai-close-*` health records stay.
- **No-shows removed.** The app no longer reads `attendance`, shows no
  late / no-show / held / released states, counts no no-shows and never asks
  for approval because of them; administrators no longer excuse. The rules
  no longer let anyone write over a booking nobody came to (only an
  administrator writes over a half hour) and no longer accept `excusedBy` /
  `excusedAt`. The board still switches the cooling off when nobody comes to
  a class or booking (energy), and still writes its `attendance` records;
  nothing reads them.

## Changed 2026-12-02

- `alarmPhotos/{eventId}` (board; administrators and staff read): the photo
  taken when an alarm began, kept for good: `jpeg`, `width`, `height`,
  `capturedAt`, `eventId` (the document id). `camera/alarm` still holds the
  last one. During an alarm or demo mode `camera/latest` is renewed every
  10 seconds (60 otherwise).
- `alerts/{id}.notify` may also have `emailWhy` / `whatsappWhy`: what the
  service answered when it refused ("404 Your instance has been Stopped due
  to non-payment.", at most 63 characters).
- `holidays/{id}` (administrator writes; everyone, the board too, reads):
  `name` (1 to 40), `from` and `to` ("2026-11-08", `from` <= `to`, both
  included), `updatedAt` (server time). On those days there are no
  classes and no bookings; the board runs no timetable cooling.
- `settings/lab.closedWeekdays`: a list of weekdays always closed, 0 is
  Monday (at most 7). No bookings on them.
- A class in a semester's `entries` may have `weeks`: "all" (or missing),
  "odd" or "even". Week 1 is the week the semester starts in, from its
  Monday. The CSV and Excel files have a ninth column, `weeks`.
- `health/{id}` closing may also write `fixNote` (at most 300) and
  `hasFixPhoto`; the photo is `health/{id}/photo/after` {`png`, `byId`},
  written by the administrator who marks it fixed. Demo records
  (`demo-...`) are no longer closed by the board.
- `/users/{uid}`: the person may change only their own `phone`, as digits
  with the country code of a Malaysian mobile ("60123456789") or "".
- `/avatars/{uid}` (people signed in read; the owner writes): `jpeg` (at
  most 150,000 bytes, about 256 px) and `updatedAt` (server time).
- Passwords: changed in the app after the current one is checked again;
  "Forgot password" sends Firebase's reset email.
- Unused code removed. The board no longer writes `attendance` records
  (nobody read them since no-shows were removed) and frees their old flash
  space; the rules no longer accept them. It still switches the cooling off
  when nobody comes. Records already in the database stay until deleted.

## Changed 2026-12-03

- Today's note (A3) removed from Home and History, with its pop-up and
  downloads. `insights/{date}` is no longer written or read; the rules no
  longer accept it. Notes already saved stay until deleted.
- "Keep on": a `slotN` command with `mode` "manual" may carry `holdMinutes`
  (1 to 720). The board keeps that output as set for that long even when
  the room looks empty, then counts the usual 15 empty minutes. While held,
  `status/live.slots.N.heldUntil` is the time it ends. A restart of the
  board ends a hold. "Back to automatic" ends it at once.
- A false gas alarm whose reading stays high (a worn sensor) can be paused
  with `control/commands.pauseAlarm` by an administrator or technician who
  made sure there is no gas: on the camera, or a person (for example the
  guard) went in. The board refuses it for heat. While paused the state is
  `paused`: no alarm, the cooling may run, nothing is sent. It becomes a new
  confirmed alarm (with its own messages) if the gas reading climbs 300 mV
  above where it was when paused for 5 s, or the room gets too hot. It ends
  at `pausedUntil`, or earlier once the air has been normal for a minute;
  if the air is still bad then, the usual checks raise a new alarm. The app
  adds an open `health` record for the gas sensor.
- Staff (viewer, technician) may write `control/commands.roomCheck`,
  acknowledge an alert, write its `report`, and mark a `health` record fixed
  (with `fixNote` and `photo/after`); other commands stay administrator-only.
- `/users/{uid}.seenNotices`: up to 50 "bookingId/start" keys of
  cancellations the person was shown, written by that person.
- `settings/lab.bookAheadDays` (1 to 30, 14 when missing): how many days
  ahead students and staff may book or ask; the rules read it for
  `bookings` and `bookingRequests`. Administrators are not limited.


## Added 2026-12-05

- `settings/lab`: the app edits the laboratory as one line in `name`
  ("Lab 1, Level 3, LEB 332"); older `building` and `roomNumber` are joined
  into it once and saved empty.
- The phone service tells technicians (and administrators) about every
  problem someone reports.

## Changed 2026-12-19 (supervisor's review)

- Three gas levels. **Low** (`state` suspected): a little gas; shown in the
  app, nobody is told. **Medium** (`state` confirmed, `level` medium): above
  the alarm level for 30 s; the app tells technicians only, no email or
  WhatsApp, the cooling keeps running. **High** (`level` high): Medium still
  there after 10 minutes with the air not back to normal, very strong gas
  (the alarm level + 800 mV for 3 s), too hot, or a technician sent
  `raiseHigh`; email, WhatsApp and the app tell everybody, the cooling goes
  off and a photo is taken. Heat is always High.
- Only a technician answers an alarm: acknowledges it, closes it with
  `roomCheck`, or raises it with `raiseHigh`. Administrators, lecturers and
  students cannot. The rules check the role, `byName` and `how`.
- A technician may close an alarm at any time; the board no longer waits
  for the readings to fall. If they are back to normal the state becomes
  normal. If not, it becomes `paused` with `pausedBy`: no alarm and nothing
  is sent, but it turns into a new alarm (with its own record) if the gas
  climbs 300 mV above where it was for 5 s, or the room gets too hot (or,
  if it was closed while too hot, 3 °C hotter). It ends once the air has
  been normal for a minute.
- `pauseAlarm` (the timed pause) is retired: the rules refuse it and the
  board ignores it. `pausedUntil` and `canPause` are no longer written.
- Slot 5 moved from GPIO3 to GPIO14 (the PIR's old pin). A light check on
  GPIO3 was tried and taken out on 2026-12-22: the board writes no
  `sys-light-*` health records.

## Changed 2026-12-21 (simpler gas flow)

- **Low**: gas a little above the room's learnt normal reading (or above
  the alarm level) for 5 s; shown in the app only. A rise above normal on
  its own never goes past Low.
- **Medium**: above the alarm level (`settings` gas level) for 30 s;
  technicians are told in the app; the cooling keeps running.
- **High**: Medium still there after 10 minutes, too hot, or a technician
  sent `raiseHigh`. The "very strong gas" rule (alarm level + 800 mV) is
  removed.
- The technician has two actions: `raiseHigh` (one confirmation) and
  `roomCheck` (one question: real, false or test). No acknowledgement
  step and no `how` in the app; the board and the rules accept a request
  without `how`.
- After `roomCheck` with the gas still high (`paused`): that same gas
  raises no new alarm, even if it climbs. The state returns to normal once
  the air has been normal for a minute; gas after that is a new alarm.
  More heat (3 °C over the closing temperature, or too hot when it was
  not) still raises a new High alarm at once.
- Thresholds shows one gas number ("Gas alarm at") and "Too hot at".
  `gasRiseMv` is kept in `settings` but no longer shown.
- Camera: automatic exposure aimed one step brighter, more gain allowed,
  low-light exposure on, and about half a second to settle before a photo.

## Changed 2026-12-22 (gas levels by strength)

- The level is how strong the reading is, not how long it lasts. With the
  default `smokeAlarmMv` 1200: **Low** above 700 mV for 5 s, **Medium** above
  900 mV for 5 s, **High** above 1200 mV for 30 s without a break. Strong gas
  goes straight to Medium. What each level does is unchanged.
- In demo mode High needs 5 s instead of 30. Low and Medium are the same.
- Still High as before: too hot, `raiseHigh`, or a Medium nobody dealt with
  for 10 minutes while the air is not back to normal.
- Closed (`paused`) below High and the gas then reaches High: a new alarm.
  A High gas alarm that was closed stays quiet until the air is normal.
- The learnt normal reading is gone, and `safety.baselineMv` with it.
- Low no longer holds the lights: they follow people as usual. Only High
  stops automatic changes.
- Thresholds shows the three levels with one slider. The AI suggestion is
  shown once under them, with Low above the day's ordinary readings.
- The alarm message gives the gas reading when it is sent.
- Low and Medium close by themselves: Low after 30 s of normal air, Medium
  after 60 s (`stage` `dismissed`, `closedAt` set, no `outcome`). `clear` is
  now only for High, which stays until a technician sends `roomCheck`.
- The board's `mq2-high` record in `health` follows Low: within 50 mV under
  it for 30 minutes (it was a fixed 800 mV).
- `smokeAlarmMv` may be set up to 4000 (it was 2000). The AI still suggests
  2000 at most.

## Changed 2026-12-22 (a class everyone left)

- A class now works like a booking: once someone came, and the room has then
  been empty for `vacancyMinutes`, the lights and the cooling go off
  (`reason` `vacancy`) and come back when someone returns before it ends.
  Before, a class kept both on to its end.
