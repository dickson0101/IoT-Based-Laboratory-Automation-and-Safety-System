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
- The app calls the board offline when `updatedAt` is over 60 s old. Stale data
  is shown with its date and never triggers anything.

## `status/live` (board, every 15 s and on every change)

| Field | Type | Meaning |
|---|---|---|
| `schema` | int | 2 |
| `temperatureC`, `humidityPercent`, `lightLux` | number or null | null: the read failed |
| `smokeMilliVolts` | int | median of the last 5 |
| `pirMotion`, `radarPresent`, `occupied` | bool | |
| `safety` | map | `state` (normal, suspected, confirmed, clear), `warmingUp`, `fault`, `causes` (list of smoke, heat), `canCheck`, `eventId` |
| `slots` | map | `"1"`..`"5"`: `{on, mode (auto, manual), reason, kind (light, cooling, none)}` |
| `demo` | map | `active`; while active also `until` and `minute` (the pretended time of day, or -1) |
| `lastCommands` | map | the last request handled: `{<key>: {id, accepted}}` |
| `cameraUrl`, `wifiRssi` | | |
| `occurredAt`, `updatedAt` | timestamp | |

`reason`: safety, manual, noShow, timetable, occupancy, vacancy, waiting, noClass, unused.

Cooling follows classes and bookings only (2026-11-27): with nothing booked
it stays off, reason `noClass`, even when someone is in. Lights still follow
people.

## `readings/{id}` (board, every 60 s; create only)

`temperatureC`, `humidityPercent`, `lightLux`, `smokeMilliVolts`, `pirMotion`,
`radarPresent`, `outputs` (slot to bool), `recordedAt`, `receivedAt`, and
`demo: true` for records made in demo mode.

`recordedAt` is the occurred-at time here: it keeps the name older records and
History's query use.

## `control/commands` (staff, merged field by field; board reads every 10 s)

| Field | Value |
|---|---|
| `slot1`..`slot5` | `{id, mode (auto, manual), on, by, at}` |
| `allAuto` | `{id, by, at}` |
| `roomCheck` | `{id, eventId, outcome (real, false, test), by, byName, at}` |
| `demo` | administrator only: `{id, on, minute (0..1439, or -1 for the real time), by, at}` |

`id` is new for every request. `by` is the sender's uid and `byName` their
profile name; the rules check both. `at` is the server
time. The board handles each id once, ignores requests over 120 s old (so a
restart replays nothing), and checks every request itself.

`control/outputs` is retired: nobody writes it and the board does not read it.

## `alerts/{eventId}` (board creates and advances; staff acknowledge)

| Field | Writer | Value |
|---|---|---|
| `schema` | board, fixed | 2 |
| `category` | board, fixed | safety, temperature, connectivity |
| `title`, `occurredAt`, `receivedAt`, `smokeMilliVolts`, `temperatureC` | board, fixed | at the start of the event |
| `stage` | board | suspected, confirmed, clear, dismissed, checked, fault, recovered |
| `causes`, `confirmedAt`, `clearedAt`, `closedAt` | board | |
| `demo` | board, fixed | true for an event that began in demo mode |
| `outcome`, `checkedBy` | board, from an accepted room check | real, false, test |
| `acknowledged`, `acknowledgedBy`, `acknowledgedById`, `acknowledgedAt` | staff, once | |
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

`smokeAlarmMv` (900..2000, default 1200) and `heatAlarmC` (35..50, default
45): the two alarm levels, set by an administrator. The rules refuse values
outside these limits and the board clamps whatever it reads to them, so no
setting can switch an alarm off. The rest follows: a strong reading is 800
mV above the smoke level, clean air 200 mV below it, and a hot room has
cleared 5 °C below its level. The board keeps them through a restart.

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

## `attendance/{date}_{sessionId}` (board; create only)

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
- The closing check (A5): once a day, after the last class or booking has
  ended and the room has been empty for a minute (10 seconds in demo mode),
  the board holds the lights on for at most 20 seconds, takes a photo and
  asks Groq's vision model what was left out. Each thing it names (at most
  five) becomes a board record `ai-close-{date}-{n}`: `location` "What
  (where)", `note` "Closing check (AI): why. Check it, then mark it fixed."
  In demo mode `demo-ai-close-{date}-{hhmm}-{n}` with `demo: true`. Without a
  Groq key in the board's secrets.h the check is skipped. It never touches
  safety, and nothing is recorded when the room is clear.

## `private/notify` (administrator; read by administrators and the board)

Who receives alarm messages: `emailOn`, `whatsappOn` (bool), `emails` and
`phones` (lists of at most 5; phones as digits with the country code),
`updatedBy` (the administrator's name), `updatedAt` (server time).

The board sends (item 14): a confirmed smoke or heat alarm by email and
WhatsApp, a new sensor problem by email. Possible smoke and an offline board
send nothing. Each alarm once per channel, at most 3 tries 30 seconds apart,
and only alarms from the last 6 hours (so a restart does not resend old
ones). Email goes through EmailJS (one message to all addresses), WhatsApp
through UltraMsg (one per number). The keys are only in the board's
`secrets.h`. The connection does not check certificates, as for Firestore
(a limitation noted in the report).

## `insights/{yyyy-mm-dd}` (A3: staff, create once)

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
  what the board reads), `classes` (`{id: {reason, by}}`), `updatedAt`. The
  board leaves those classes out of that day only: no early cooling, no
  "nobody came".
- `settings/lab` may have `semesterFrom` and `semesterTo` ("2026-09-01", or
  null). Outside them the weekly classes do not happen: the board passes an
  empty week, and the app shows no classes and lets the time be booked.
- `camera/alarm` (board): the photo taken when an alarm began, with
  `eventId`. `camera/closing` (board): the closing check's photo with
  `result` ("found", "clear", "unavailable") and `items` (what AI saw left
  out). Both have `jpeg`, `width`, `height`, `capturedAt`.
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
