// Checks firestore.rules on the Firestore emulator (project demo-laboratory:
// nothing here reaches the real database). The writes copy what
// lib/data/lab_cloud.dart and the firmware send, so a rule that blocks the
// app or lets a trick through shows up here.
//
// Run from this folder: npm test   (needs Java 21 for the emulator)

import { readFileSync } from 'node:fs';
import { after, before, beforeEach, describe, test } from 'node:test';

import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} from '@firebase/rules-unit-testing';
import {
  arrayRemove,
  arrayUnion,
  Bytes,
  deleteDoc,
  doc,
  getDoc,
  runTransaction,
  setDoc,
  serverTimestamp,
  Timestamp,
  updateDoc,
  writeBatch,
} from 'firebase/firestore';

const LAB = 'labs/lab-b03';
const people = {
  admin: { name: 'Ada Admin', role: 'administrator' },
  // Repairs (marks problems fixed); a role of its own again since 2026-12-05.
  tech: { name: 'Tom Tech', role: 'technician' },
  lecturer: { name: 'Lee Lecturer', role: 'viewer' },
  student: { name: 'Sam Student', role: 'student' },
  other: { name: 'Olivia Other', role: 'student' },
  board: { name: 'Lab board', role: 'device' },
};

let env;

before(async () => {
  env = await initializeTestEnvironment({
    projectId: 'demo-laboratory',
    firestore: { rules: readFileSync(process.env.RULES_FILE ?? new URL('../firestore.rules', import.meta.url), 'utf8') },
  });
});

after(async () => {
  await env?.cleanup();
});

beforeEach(async () => {
  await env.clearFirestore();
  await seed(async (db) => {
    for (const [uid, p] of Object.entries(people)) {
      await setDoc(doc(db, `users/${uid}`), { ...p, email: `${uid}@example.test`, phone: '' });
    }
  });
});

/** Writes with the rules switched off: the state a test starts from. */
function seed(body) {
  return env.withSecurityRulesDisabled((ctx) => body(ctx.firestore()));
}

/** The database as that person sees it. 'stranger' has an account but no profile. */
function as(uid) {
  return env.authenticatedContext(uid).firestore();
}

// --- Lab time (UTC+8), as in the rules' labMillis -------------------------

const DAY = 86400000;
const labNow = () => Date.now() + 8 * 3600000;
const labDate = (offsetDays = 0) =>
  new Date(labNow() + offsetDays * DAY).toISOString().slice(0, 10);
const labMinuteNow = () => Math.floor((labNow() % DAY) / 60000);

// --- The app's writes (lib/data/lab_cloud.dart) ---------------------------

function booking(id, by, date, start, end, purpose = 'Project work') {
  const slots = [];
  for (let m = start; m < end; m += 30) slots.push(m / 30);
  return { id, byId: by, byName: people[by].name, date, start, end, purpose, slots };
}

function writeBooking(db, w, b, approvedBy) {
  w.set(doc(db, `${LAB}/bookingRecords/${b.id}`), {
    date: b.date, start: b.start, end: b.end, purpose: b.purpose,
    byId: b.byId, byName: b.byName, changes: [], createdAt: serverTimestamp(),
  });
  for (const slot of b.slots) {
    w.set(doc(db, `${LAB}/bookings/${b.date}_${slot}`), {
      date: b.date, slot, bookingId: b.id, purpose: b.purpose,
      byId: b.byId, byName: b.byName,
      ...(approvedBy ? { approvedBy } : {}),
      createdAt: serverTimestamp(),
    });
  }
}

const usageRef = (db, b) => doc(db, `${LAB}/bookingUsage/${b.date}_${b.byId}`);

/** createBooking with a limit: the person's list grows, then the half hours. */
function createBooking(db, b, { knownSlots = [] } = {}) {
  return runTransaction(db, async (tx) => {
    const stored = (await tx.get(usageRef(db, b))).data()?.slots ?? knownSlots;
    for (const slot of b.slots) await tx.get(doc(db, `${LAB}/bookings/${b.date}_${slot}`));
    tx.set(usageRef(db, b), {
      date: b.date, byId: b.byId,
      slots: [...new Set([...stored, ...b.slots])].sort((x, y) => x - y),
    });
    writeBooking(db, tx, b);
  });
}

/** An administrator's own booking: no list, no limit. */
function createAdminBooking(db, b) {
  const w = writeBatch(db);
  writeBooking(db, w, b);
  return w.commit();
}

function requestBooking(db, b) {
  return setDoc(doc(db, `${LAB}/bookingRequests/${b.id}`), {
    date: b.date, start: b.start, end: b.end, purpose: b.purpose,
    byId: b.byId, byName: b.byName, status: 'waiting', createdAt: serverTimestamp(),
  });
}

function approveBooking(db, b, byName) {
  return runTransaction(db, async (tx) => {
    const request = doc(db, `${LAB}/bookingRequests/${b.id}`);
    await tx.get(request);
    writeBooking(db, tx, b, byName);
    tx.set(usageRef(db, b), { date: b.date, byId: b.byId, slots: arrayUnion(...b.slots) }, { merge: true });
    tx.update(request, { status: 'approved', decidedBy: byName, decidedAt: serverTimestamp() });
  });
}

/** cancelBooking: a person gets eight half hours back per write. */
async function cancelBooking(db, b, removed, byName, { batch = 8 } = {}) {
  const batches = [];
  for (let i = 0; i < removed.slots.length; i += batch) batches.push(removed.slots.slice(i, i + batch));
  await runTransaction(db, async (tx) => {
    for (const slot of removed.slots) await tx.get(doc(db, `${LAB}/bookings/${b.date}_${slot}`));
    const counted = (await tx.get(usageRef(db, b))).exists();
    for (const slot of removed.slots) tx.delete(doc(db, `${LAB}/bookings/${b.date}_${slot}`));
    tx.update(doc(db, `${LAB}/bookingRecords/${b.id}`), {
      changes: arrayUnion({
        kind: 'cancelled', start: removed.start, end: removed.end, byName, reason: '', toName: '',
      }),
    });
    if (counted) tx.update(usageRef(db, b), { slots: arrayRemove(...batches[0]) });
  });
  for (const rest of batches.slice(1)) {
    await runTransaction(db, async (tx) => {
      if (!(await tx.get(usageRef(db, b))).exists()) return;
      tx.update(usageRef(db, b), { slots: arrayRemove(...rest) });
    });
  }
}

/** Puts a booking in place without the rules (for example one in the past). */
function seedBooking(b, { usage = true } = {}) {
  return seed(async (db) => {
    const w = writeBatch(db);
    writeBooking(db, w, b);
    if (usage) w.set(usageRef(db, b), { date: b.date, byId: b.byId, slots: b.slots });
    await w.commit();
  });
}

// ==========================================================================

describe('people and roles', () => {
  test('an account without a profile reads nothing but learns it has none', async () => {
    await seed((db) => setDoc(doc(db, `${LAB}/status/live`), { schema: 2 }));
    const db = as('stranger');
    await assertSucceeds(getDoc(doc(db, 'users/stranger')));
    await assertFails(getDoc(doc(db, `${LAB}/status/live`)));
    await assertFails(getDoc(doc(db, 'users/admin')));
    await assertFails(setDoc(doc(db, 'users/stranger'), { name: 'Me', role: 'administrator' }));
  });

  test('only an administrator creates profiles and changes roles', async () => {
    const profile = { name: 'New', email: 'n@example.test', role: 'student', phone: '' };
    await assertSucceeds(setDoc(doc(as('admin'), 'users/new'), profile));
    await assertFails(setDoc(doc(as('tech'), 'users/new2'), profile));
    await assertFails(updateDoc(doc(as('student'), 'users/student'), { role: 'administrator' }));
    await assertFails(setDoc(doc(as('admin'), 'users/new3'), { ...profile, role: 'Administrator' }));
    // Technician is a role of its own again (2026-12-05).
    await assertSucceeds(setDoc(doc(as('admin'), 'users/new4'), { ...profile, role: 'technician' }));
  });

  test('the app saves a profile with a merge, as saveUser does', async () => {
    await assertSucceeds(setDoc(doc(as('admin'), 'users/lecturer'),
      { name: 'Lee L.', email: 'lecturer@example.test', role: 'viewer', phone: '012' }, { merge: true }));
  });

  test('an administrator cannot delete their own profile, but can delete others', async () => {
    await assertFails(deleteDoc(doc(as('admin'), 'users/admin')));
    await assertSucceeds(deleteDoc(doc(as('admin'), 'users/other')));
  });

  test('only an administrator reads other people', async () => {
    await assertSucceeds(getDoc(doc(as('admin'), 'users/student')));
    await assertFails(getDoc(doc(as('tech'), 'users/student')));
    await assertFails(getDoc(doc(as('lecturer'), 'users/student')));
    await assertFails(getDoc(doc(as('student'), 'users/admin')));
  });
});

describe('the board', () => {
  test('writes status, readings and camera with server time', async () => {
    const db = as('board');
    await assertSucceeds(setDoc(doc(db, `${LAB}/status/live`), { schema: 2, updatedAt: serverTimestamp() }));
    await assertSucceeds(setDoc(doc(db, `${LAB}/readings/r1`), { smokeMilliVolts: 550, receivedAt: serverTimestamp() }));
    await assertSucceeds(setDoc(doc(db, `${LAB}/camera/latest`), { jpeg: 'x' }));
    // Attendance is no longer kept (2026-12-02).
    await assertFails(setDoc(doc(db, `${LAB}/attendance/a1`), { result: 'noShow', receivedAt: serverTimestamp() }));
  });

  test('cannot backdate, and readings cannot be changed or deleted', async () => {
    const db = as('board');
    await assertFails(setDoc(doc(db, `${LAB}/status/live`), { schema: 2, updatedAt: Timestamp.fromMillis(0) }));
    await assertSucceeds(setDoc(doc(db, `${LAB}/readings/r1`), { smokeMilliVolts: 550, receivedAt: serverTimestamp() }));
    await assertFails(setDoc(doc(db, `${LAB}/readings/r1`), { smokeMilliVolts: 1, receivedAt: serverTimestamp() }));
    await assertFails(deleteDoc(doc(as('admin'), `${LAB}/readings/r1`)));
  });

  test('people cannot pretend to be the board', async () => {
    for (const uid of ['admin', 'tech', 'student']) {
      await assertFails(setDoc(doc(as(uid), `${LAB}/status/live`), { schema: 2, updatedAt: serverTimestamp() }));
      await assertFails(setDoc(doc(as(uid), `${LAB}/attendance/x_${uid}`), { result: 'arrived', receivedAt: serverTimestamp() }));
    }
  });

  test('reads the commands but cannot send them', async () => {
    await seed((db) => setDoc(doc(db, `${LAB}/control/commands`), {}));
    await assertSucceeds(getDoc(doc(as('board'), `${LAB}/control/commands`)));
    await assertFails(setDoc(doc(as('board'), `${LAB}/control/commands`),
      { slot1: { id: 'c', mode: 'manual', on: true, by: 'board', at: serverTimestamp() } }, { mergeFields: ['slot1'] }));
  });

  test('the old control/outputs is closed', async () => {
    await assertFails(setDoc(doc(as('admin'), `${LAB}/control/outputs`), { slots: { 1: true } }));
  });
});

describe('commands from the app', () => {
  const send = (uid, key, fields) => setDoc(doc(as(uid), `${LAB}/control/commands`),
    { [key]: { ...fields, by: uid, at: serverTimestamp() } }, { mergeFields: [key] });

  test('an administrator switches a light; staff and students cannot', async () => {
    await assertSucceeds(send('admin', 'slot1', { id: 'a', mode: 'manual', on: true }));
    await assertFails(send('tech', 'slot1', { id: 'a2', mode: 'manual', on: true }));
    await assertSucceeds(send('admin', 'allAuto', { id: 'b' }));
    await assertFails(send('lecturer', 'slot1', { id: 'c', mode: 'manual', on: true }));
    await assertFails(send('student', 'slot2', { id: 'd', mode: 'manual', on: false }));
  });

  test('a command cannot carry somebody else as sender', async () => {
    await assertFails(setDoc(doc(as('tech'), `${LAB}/control/commands`),
      { slot1: { id: 'e', mode: 'manual', on: true, by: 'admin', at: serverTimestamp() } }, { mergeFields: ['slot1'] }));
  });

  // Supervisor's review, 2026-12-19: only a technician answers an alarm.
  test('a technician closes an alarm, with the real name and how it was checked', async () => {
    const check = (more) => ({ eventId: 'ev', outcome: 'false', how: 'camera', byName: 'Tom Tech', ...more });
    await assertSucceeds(send('tech', 'roomCheck', check({ id: 'f' })));
    await assertSucceeds(send('tech', 'roomCheck', check({ id: 'f2', outcome: 'real', how: 'person' })));
    await assertFails(send('tech', 'roomCheck', check({ id: 'g', byName: 'Ada Admin' })));
    await assertFails(send('tech', 'roomCheck', check({ id: 'g2', how: 'guess' })));
    await assertFails(send('tech', 'roomCheck', check({ id: 'g3', outcome: 'maybe' })));
    // 2026-12-21: how it was checked is no longer asked.
    await assertSucceeds(send('tech', 'roomCheck', { id: 'f3', eventId: 'ev', outcome: 'test', byName: 'Tom Tech' }));
  });

  test('administrators, lecturers and students cannot close an alarm', async () => {
    await assertFails(send('admin', 'roomCheck', { id: 'k1', eventId: 'ev', outcome: 'false', how: 'camera', byName: 'Ada Admin' }));
    await assertFails(send('lecturer', 'roomCheck', { id: 'k2', eventId: 'ev', outcome: 'real', how: 'camera', byName: 'Lee Lecturer' }));
    await assertFails(send('student', 'roomCheck', { id: 'k3', eventId: 'ev', outcome: 'false', how: 'camera', byName: 'Sam Student' }));
  });

  test('only a technician raises an alarm to High', async () => {
    const raise = (more) => ({ eventId: 'ev', how: 'camera', ...more });
    await assertSucceeds(send('tech', 'raiseHigh', raise({ id: 'r1', byName: 'Tom Tech' })));
    await assertFails(send('tech', 'raiseHigh', raise({ id: 'r2', byName: 'Ada Admin' })));
    // 2026-12-21: no "how" needed; a wrong one is still refused.
    await assertSucceeds(send('tech', 'raiseHigh', { id: 'r3', eventId: 'ev', byName: 'Tom Tech' }));
    await assertFails(send('tech', 'raiseHigh', raise({ id: 'r3b', how: 'guess', byName: 'Tom Tech' })));
    await assertFails(send('admin', 'raiseHigh', raise({ id: 'r4', byName: 'Ada Admin' })));
    await assertFails(send('lecturer', 'raiseHigh', raise({ id: 'r5', byName: 'Lee Lecturer' })));
    await assertFails(send('student', 'raiseHigh', raise({ id: 'r6', byName: 'Sam Student' })));
  });

  test('the old pause request is closed', async () => {
    await assertFails(send('tech', 'pauseAlarm', { id: 'p', eventId: 'ev', minutes: 60, how: 'camera', byName: 'Tom Tech' }));
  });

  test('only an administrator starts demo mode', async () => {
    await assertSucceeds(send('admin', 'demo', { id: 'h', on: true, minute: 600 }));
    await assertFails(send('tech', 'demo', { id: 'i', on: true, minute: 600 }));
  });
});

describe('alerts', () => {
  const alertPath = `${LAB}/alerts/ev1`;
  beforeEach(() => seed((db) => setDoc(doc(db, alertPath), {
    schema: 2, category: 'safety', title: 'Smoke', stage: 'suspected', receivedAt: Timestamp.now(),
  })));

  const acknowledge = (uid) => {
    const db = as(uid);
    return runTransaction(db, async (tx) => {
    const ref = doc(db, alertPath);
    await tx.get(ref);
    tx.update(ref, {
      acknowledged: true, acknowledgedBy: people[uid].name, acknowledgedById: uid, acknowledgedAt: serverTimestamp(),
    });
  });
  };

  test('the board creates with schema 2 and moves the stage along', async () => {
    await assertSucceeds(setDoc(doc(as('board'), `${LAB}/alerts/ev2`),
      { schema: 2, category: 'safety', stage: 'suspected', receivedAt: serverTimestamp() }));
    await assertSucceeds(updateDoc(doc(as('board'), alertPath), { stage: 'confirmed' }));
    await assertFails(updateDoc(doc(as('board'), alertPath), { title: 'Changed' }));
    // Raised to High by a technician, then closed by one.
    await assertSucceeds(updateDoc(doc(as('board'), alertPath), { level: 'high', raisedBy: 'Tom Tech' }));
    await assertSucceeds(updateDoc(doc(as('board'), alertPath), {
      stage: 'checked', outcome: 'false', checkedBy: 'Tom Tech', checkedHow: 'camera',
    }));
    await assertFails(updateDoc(doc(as('board'), alertPath), { pausedUntil: Timestamp.now() }));
    await assertFails(updateDoc(doc(as('tech'), alertPath), { checkedHow: 'person' }));
  });

  test('only a technician takes it, once', async () => {
    await assertFails(acknowledge('student'));
    await assertFails(acknowledge('lecturer'));
    await assertFails(acknowledge('admin'));
    await assertSucceeds(acknowledge('tech'));
    await assertFails(acknowledge('tech'));
  });

  test('staff and administrators write the report; nobody deletes', async () => {
    await assertSucceeds(updateDoc(doc(as('admin'), alertPath), { report: 'Burnt toast' }));
    await assertSucceeds(updateDoc(doc(as('tech'), alertPath), { report: 'x' }));
    await assertFails(updateDoc(doc(as('student'), alertPath), { report: 'x' }));
    await assertFails(deleteDoc(doc(as('admin'), alertPath)));
  });
});

describe('lab set-up', () => {
  test('an administrator saves settings within range', async () => {
    const ref = (uid) => doc(as(uid), `${LAB}/settings/lab`);
    await assertSucceeds(setDoc(ref('admin'), { name: 'B03', bookingLimitMinutes: 120 }, { merge: true }));
    await assertSucceeds(setDoc(ref('admin'), { bookingLimitMinutes: 0 }, { merge: true }));
    await assertFails(setDoc(ref('admin'), { bookingLimitMinutes: 2000 }, { merge: true }));
    await assertFails(setDoc(ref('tech'), { bookingLimitMinutes: 600 }, { merge: true }));
  });

  test('alarm levels move only within limits, and only by an administrator', async () => {
    const ref = (uid) => doc(as(uid), `${LAB}/settings/lab`);
    await assertSucceeds(setDoc(ref('admin'), { smokeAlarmMv: 1500, heatAlarmC: 40 }, { merge: true }));
    await assertSucceeds(setDoc(ref('admin'), { smokeAlarmMv: 900, heatAlarmC: 50 }, { merge: true }));
    await assertSucceeds(setDoc(ref('admin'), { smokeAlarmMv: 4000 }, { merge: true }));
    await assertFails(setDoc(ref('admin'), { smokeAlarmMv: 4050 }, { merge: true }));
    await assertFails(setDoc(ref('admin'), { smokeAlarmMv: 5000 }, { merge: true }));
    await assertFails(setDoc(ref('admin'), { smokeAlarmMv: 800 }, { merge: true }));
    await assertFails(setDoc(ref('admin'), { heatAlarmC: 60 }, { merge: true }));
    await assertSucceeds(setDoc(ref('admin'), { heatAlarmC: 30 }, { merge: true }));
    await assertFails(setDoc(ref('admin'), { heatAlarmC: 29 }, { merge: true }));
    await assertFails(setDoc(ref('admin'), { heatAlarmC: 40.5 }, { merge: true }));
    await assertFails(setDoc(ref('tech'), { smokeAlarmMv: 1500 }, { merge: true }));
  });

  test('devices need a real slot and kind', async () => {
    const ref = doc(as('admin'), `${LAB}/devices/front`);
    await assertSucceeds(setDoc(ref, { name: 'Front', kind: 'light', zone: 'front', slot: 2 }));
    await assertFails(setDoc(ref, { name: 'Front', kind: 'light', zone: 'front', slot: 6 }));
    await assertFails(setDoc(doc(as('tech'), `${LAB}/devices/x`), { name: 'X', kind: 'light', zone: '', slot: 5 }));
  });

  test('an administrator edits the timetable; staff cannot', async () => {
    await assertSucceeds(setDoc(doc(as('admin'), `${LAB}/timetable/week`), { entries: [], updatedAt: serverTimestamp() }));
    await assertFails(setDoc(doc(as('tech'), `${LAB}/timetable/week`), { entries: [] }));
    await assertFails(setDoc(doc(as('lecturer'), `${LAB}/timetable/week`), { entries: [] }));
  });
});

describe('problem reports', () => {
  test('a person reports with a photo; a technician marks it fixed', async () => {
    const db = as('student');
    const w = writeBatch(db);
    const ref = doc(db, `${LAB}/health/h1`);
    w.set(ref, {
      source: 'user', location: 'Bench 2', note: 'Socket loose', byId: 'student', byName: 'Sam Student',
      status: 'open', hasPhoto: true, createdAt: serverTimestamp(),
    });
    w.set(doc(db, `${LAB}/health/h1/photo/main`), { png: Bytes.fromUint8Array(new Uint8Array([1, 2, 3])), byId: 'student' });
    await assertSucceeds(w.commit());
    await assertFails(updateDoc(doc(as('student'), `${LAB}/health/h1`), { status: 'fixed', fixedBy: 'Sam Student', fixedAt: serverTimestamp() }));
    // Lecturers only report (2026-12-05); technicians repair.
    await assertFails(updateDoc(doc(as('lecturer'), `${LAB}/health/h1`), { status: 'fixed', fixedBy: 'Lee Lecturer', fixedAt: serverTimestamp() }));
    await assertSucceeds(updateDoc(doc(as('tech'), `${LAB}/health/h1`), { status: 'fixed', fixedBy: 'Tom Tech', fixedAt: serverTimestamp() }));
    await assertSucceeds(updateDoc(doc(as('admin'), `${LAB}/health/h1`), { status: 'fixed', fixedBy: 'Ada Admin', fixedAt: serverTimestamp() }));
  });

  test('the board closes its own record when the sensor works again', async () => {
    await seed(async (db) => {
      await setDoc(doc(db, `${LAB}/health/sys-dht-1`), {
        source: 'system', location: 'DHT11', note: 'Silent', status: 'open', createdAt: Timestamp.now(),
      });
      await setDoc(doc(db, `${LAB}/health/h-person`), {
        source: 'user', location: 'Bench', note: 'Loose', byId: 'student', byName: 'Sam Student',
        status: 'open', createdAt: Timestamp.now(),
      });
    });
    const close = (id, extra = {}) => updateDoc(doc(as('board'), `${LAB}/health/${id}`), {
      status: 'fixed', fixedBy: 'the board', fixedAt: serverTimestamp(), ...extra,
    });
    await assertFails(close('sys-dht-1', { note: 'Changed' }));
    await assertFails(close('h-person'));
    await assertSucceeds(close('sys-dht-1'));
    // Closed once; the board does not close it again.
    await assertFails(close('sys-dht-1'));
  });

  test('nobody reports in somebody else\'s name', async () => {
    await assertFails(setDoc(doc(as('student'), `${LAB}/health/h2`), {
      source: 'user', location: '', note: 'x', byId: 'other', byName: 'Olivia Other', status: 'open', createdAt: serverTimestamp(),
    }));
  });
});

// ==========================================================================

describe('bookings within the daily limit (O5)', () => {
  const tomorrow = labDate(1);

  test('exactly 2 hours is approved straight away', async () => {
    await assertSucceeds(createBooking(as('student'), booking('b-2h', 'student', tomorrow, 600, 720)));
  });

  test('2 hours 30 is refused', async () => {
    await assertFails(createBooking(as('student'), booking('b-25h', 'student', tomorrow, 600, 750)));
  });

  test('two bookings on one day share the limit', async () => {
    await assertSucceeds(createBooking(as('student'), booking('b-a', 'student', tomorrow, 480, 570)));
    await assertSucceeds(createBooking(as('student'), booking('b-b', 'student', tomorrow, 600, 630)));
    await assertFails(createBooking(as('student'), booking('b-c', 'student', tomorrow, 660, 690)));
  });

  test('the administrator\'s limit setting is followed', async () => {
    await seed((db) => setDoc(doc(db, `${LAB}/settings/lab`), { bookingLimitMinutes: 60 }));
    await assertFails(createBooking(as('student'), booking('b-90', 'student', tomorrow, 600, 690)));
    await assertSucceeds(createBooking(as('student'), booking('b-60', 'student', tomorrow, 600, 660)));
  });

  test('with no limit set (0) a student books 10 hours, still counted', async () => {
    await seed((db) => setDoc(doc(db, `${LAB}/settings/lab`), { bookingLimitMinutes: 0 }));
    const db = as('student');
    const b = booking('b-open', 'student', tomorrow, 480, 1080);
    // createBooking with limitMinutes null: the list grows with arrayUnion.
    await assertSucceeds(runTransaction(db, async (tx) => {
      for (const slot of b.slots) await tx.get(doc(db, `${LAB}/bookings/${b.date}_${slot}`));
      tx.set(usageRef(db, b), { date: b.date, byId: b.byId, slots: arrayUnion(...b.slots) }, { merge: true });
      writeBooking(db, tx, b);
    }));
  });

  test('staff, old name or new, have the same limit', async () => {
    await assertFails(createBooking(as('lecturer'), booking('b-l', 'lecturer', tomorrow, 480, 690)));
    await assertFails(createBooking(as('tech'), booking('b-t', 'tech', tomorrow, 480, 690)));
  });

  test('writing half hours without the list (bypassing the app) is refused', async () => {
    const db = as('student');
    const w = writeBatch(db);
    writeBooking(db, w, booking('b-raw', 'student', tomorrow, 600, 660));
    await assertFails(w.commit());
  });

  test('shrinking the list by hand to make room is refused while still booked', async () => {
    const b = booking('b-keep', 'student', tomorrow, 600, 720);
    await assertSucceeds(createBooking(as('student'), b));
    await assertFails(updateDoc(usageRef(as('student'), b), { slots: [] }));
  });

  test('cannot book in somebody else\'s name', async () => {
    await assertFails(createBooking(as('student'), booking('b-name', 'other', tomorrow, 600, 660)));
  });

  test('cannot put a half hour under another booking\'s id', async () => {
    await seedBooking(booking('b-theirs', 'other', tomorrow, 480, 540));
    const db = as('student');
    const mine = booking('b-theirs', 'student', tomorrow, 600, 630);
    await assertFails(setDoc(doc(db, `${LAB}/bookings/${tomorrow}_20`), {
      date: tomorrow, slot: 20, bookingId: 'b-theirs', purpose: 'x', byId: 'student', byName: mine.byName, createdAt: serverTimestamp(),
    }));
  });

  test('a taken half hour cannot be written over', async () => {
    await seedBooking(booking('b-first', 'other', tomorrow, 600, 660));
    await assertFails(createBooking(as('student'), booking('b-second', 'student', tomorrow, 630, 690)));
  });

  test('at most 14 days ahead', async () => {
    await assertSucceeds(createBooking(as('student'), booking('b-13d', 'student', labDate(13), 600, 660)));
    await assertFails(createBooking(as('student'), booking('b-15d', 'student', labDate(15), 600, 660)));
  });

  test('the administrator chooses how far ahead (3 days here)', async () => {
    await seed((db) => setDoc(doc(db, `${LAB}/settings/lab`), { bookAheadDays: 3 }));
    await assertSucceeds(createBooking(as('student'), booking('b-2d', 'student', labDate(2), 600, 660)));
    await assertFails(createBooking(as('student'), booking('b-5d', 'student', labDate(5), 600, 660)));
  });

  test('the gas rise above normal is 100 to 1000 mV', async () => {
    const ref = doc(as('admin'), `${LAB}/settings/lab`);
    await assertSucceeds(setDoc(ref, { gasRiseMv: 250 }, { merge: true }));
    await assertFails(setDoc(ref, { gasRiseMv: 50 }, { merge: true }));
    await assertFails(setDoc(ref, { gasRiseMv: 1500 }, { merge: true }));
    await assertFails(setDoc(doc(as('lecturer'), `${LAB}/settings/lab`), { gasRiseMv: 250 }, { merge: true }));
  });

  test('how far ahead is 1 to 30 days', async () => {
    const ref = doc(as('admin'), `${LAB}/settings/lab`);
    await assertSucceeds(setDoc(ref, { bookAheadDays: 3 }, { merge: true }));
    await assertFails(setDoc(ref, { bookAheadDays: 0 }, { merge: true }));
    await assertFails(setDoc(ref, { bookAheadDays: 31 }, { merge: true }));
    await assertFails(setDoc(ref, { bookAheadDays: '3' }, { merge: true }));
  });

  test('a half hour that has started cannot be booked new', async () => {
    const slot = Math.floor(labMinuteNow() / 30);
    if (slot === 0) return; // just after midnight: nothing earlier today
    await assertFails(createBooking(as('student'), booking('b-past', 'student', labDate(0), (slot - 1) * 30, slot * 30)));
  });

  test('an administrator books 10 hours of their own', async () => {
    await assertSucceeds(createAdminBooking(as('admin'), booking('b-admin', 'admin', labDate(20), 480, 1080)));
  });
});

describe('requests above the limit', () => {
  const day = labDate(2);

  test('a student asks for 10 hours and an administrator approves', async () => {
    const b = booking('r-10h', 'student', day, 480, 1080);
    await assertSucceeds(requestBooking(as('student'), b));
    await assertFails(approveBooking(as('tech'), b, 'Tom Tech'));
    await assertSucceeds(approveBooking(as('admin'), b, 'Ada Admin'));
  });

  test('approving needs the administrator\'s own name', async () => {
    const b = booking('r-name', 'student', day, 480, 600);
    await requestBooking(as('student'), b);
    await assertFails(approveBooking(as('admin'), b, 'Somebody Else'));
  });

  test('declined once stays declined', async () => {
    const b = booking('r-no', 'student', day, 480, 600);
    await requestBooking(as('student'), b);
    const ref = doc(as('admin'), `${LAB}/bookingRequests/${b.id}`);
    await assertSucceeds(updateDoc(ref, { status: 'declined', decidedBy: 'Ada Admin', decidedAt: serverTimestamp() }));
    await assertFails(updateDoc(ref, { status: 'approved', decidedBy: 'Ada Admin', decidedAt: serverTimestamp() }));
  });

  test('a request holds no time: someone else can still book it', async () => {
    await requestBooking(as('student'), booking('r-hold', 'student', day, 480, 1080));
    await assertSucceeds(createBooking(as('other'), booking('b-free', 'other', day, 600, 660)));
  });

  test('a person reads only their own requests', async () => {
    await requestBooking(as('student'), booking('r-own', 'student', day, 480, 600));
    await assertSucceeds(getDoc(doc(as('student'), `${LAB}/bookingRequests/r-own`)));
    await assertFails(getDoc(doc(as('other'), `${LAB}/bookingRequests/r-own`)));
  });

  test('a request cannot be made already approved, nor beyond 14 days', async () => {
    const db = as('student');
    await assertFails(setDoc(doc(db, `${LAB}/bookingRequests/r-cheat`), {
      date: day, start: 480, end: 600, purpose: 'x', byId: 'student', byName: 'Sam Student', status: 'approved', createdAt: serverTimestamp(),
    }));
    await assertFails(requestBooking(db, booking('r-far', 'student', labDate(20), 480, 600)));
  });
});

describe('cancelling (O6: cannot come)', () => {
  const tomorrow = labDate(1);

  test('a person cancels their own 2 hours before it starts and gets the time back', async () => {
    const b = booking('c-own', 'student', tomorrow, 600, 720);
    await assertSucceeds(createBooking(as('student'), b));
    await assertSucceeds(cancelBooking(as('student'), b, b, 'Sam Student'));
    const usage = await getDoc(usageRef(as('student'), b));
    if (usage.data().slots.length !== 0) throw new Error('time not given back');
    // The freed time can be booked again.
    await assertSucceeds(createBooking(as('student'), booking('c-again', 'student', tomorrow, 600, 720)));
  });

  test('a person cancels an approved 10-hour booking, eight half hours per write', async () => {
    const b = booking('c-long', 'student', tomorrow, 480, 1080);
    await seedBooking(b);
    await assertSucceeds(cancelBooking(as('student'), b, b, 'Sam Student'));
  });

  test('cannot cancel somebody else\'s', async () => {
    const b = booking('c-theirs', 'other', tomorrow, 600, 660);
    await seedBooking(b);
    await assertFails(cancelBooking(as('student'), b, b, 'Sam Student'));
  });

  test('cannot mark it cancelled while keeping the half hours', async () => {
    const b = booking('c-keep', 'student', tomorrow, 600, 660);
    await seedBooking(b);
    await assertFails(updateDoc(doc(as('student'), `${LAB}/bookingRecords/${b.id}`), {
      changes: arrayUnion({ kind: 'cancelled', start: 600, end: 660, byName: 'Sam Student', reason: '', toName: '' }),
    }));
  });

  test('cannot cancel once it has started (an administrator can)', async () => {
    const slot = Math.floor(labMinuteNow() / 30);
    if (slot === 0 || slot >= 47) return;
    const b = booking('c-late', 'student', labDate(0), (slot - 1) * 30, (slot + 1) * 30);
    await seedBooking(b);
    await assertFails(cancelBooking(as('student'), b, b, 'Sam Student'));
    await assertSucceeds(cancelBooking(as('admin'), b, b, 'Ada Admin', { batch: 48 }));
  });

  test('records are history: changes are only added to', async () => {
    const b = booking('c-hist', 'student', tomorrow, 600, 660);
    await seedBooking(b);
    await seed((db) => updateDoc(doc(db, `${LAB}/bookingRecords/${b.id}`), {
      changes: [{ kind: 'moved', start: 600, end: 630, byName: 'Ada Admin', reason: '', toName: 'Lee Lecturer' }],
    }));
    await assertFails(updateDoc(doc(as('admin'), `${LAB}/bookingRecords/${b.id}`), { changes: [] }));
    await assertFails(updateDoc(doc(as('admin'), `${LAB}/bookingRecords/${b.id}`), { byName: 'Nobody' }));
  });
});

describe('no take-over (removed 2026-12-01)', () => {
  test('a booking nobody came to stays theirs, and nobody excuses', async (t) => {
    const minute = labMinuteNow();
    if (minute < 30 || minute > 1380) return t.skip('too close to midnight');
    const slot = Math.floor(minute / 30);
    const b = booking('n-gone', 'student', labDate(0), (slot - 1) * 30, (slot + 2) * 30);
    await seedBooking(b);
    await seed((db) => setDoc(doc(db, `${LAB}/attendance/${b.date}_${b.id}`), {
      date: labDate(0), result: 'notArrived', start: b.start, receivedAt: Timestamp.now(),
    }));
    const take = booking('t-other', 'other', labDate(0), slot * 30, (slot + 1) * 30);
    const db = as('other');
    await assertFails(runTransaction(db, async (tx) => {
      await tx.get(usageRef(db, take));
      for (const s of take.slots) await tx.get(doc(db, `${LAB}/bookings/${take.date}_${s}`));
      tx.set(usageRef(db, take), { date: take.date, byId: take.byId, slots: take.slots });
      writeBooking(db, tx, take);
    }));
    await assertFails(updateDoc(doc(as('admin'), `${LAB}/bookingRecords/${b.id}`),
      { excusedBy: 'Ada Admin', excusedAt: serverTimestamp() }));
  });
});

describe("daily notes (removed 2026-12-03)", () => {
  test('nobody writes them any more', async () => {
    const day = labDate(0);
    await assertFails(setDoc(doc(as('admin'), `${LAB}/insights/${day}`), {
      text: 'A quiet day.', model: 'x', byId: 'admin', createdAt: serverTimestamp(),
    }));
  });
});

describe('the board offline', () => {
  const seen = Timestamp.fromMillis(Date.now() - 70000);
  const id = `offline-${seen.toMillis()}`;
  const ref = (uid, name = id) => doc(as(uid), `${LAB}/alerts/${name}`);
  const record = (uid, extra = {}) => ({
    schema: 2, kind: 'offline', category: 'connectivity', title: 'Board offline', stage: 'fault',
    occurredAt: seen, receivedAt: serverTimestamp(), demo: false, byId: uid, ...extra,
  });
  const live = (updatedAt) => seed((db) => setDoc(doc(db, `${LAB}/status/live`), { updatedAt }));
  beforeEach(() => live(seen));

  test('an administrator records it, says how the messages went, and closes it', async () => {
    await assertSucceeds(setDoc(ref('admin'), record('admin')));
    await assertSucceeds(updateDoc(ref('admin'), { notify: { email: 'accepted' } }));
    await assertSucceeds(updateDoc(ref('admin'), { stage: 'recovered', closedAt: Timestamp.now() }));
    await assertFails(updateDoc(ref('admin'), { title: 'Other' }));
    await assertFails(updateDoc(ref('admin'), { stage: 'confirmed' }));
    await assertFails(updateDoc(ref('tech'), { stage: 'fault' }));
  });

  test('nobody else, and nothing else, can be recorded', async () => {
    for (const uid of ['tech', 'lecturer', 'student']) await assertFails(setDoc(ref(uid), record(uid)));
    await assertFails(setDoc(ref('admin'), record('admin', { title: 'Fire' })));
    await assertFails(setDoc(ref('admin'), record('admin', { stage: 'confirmed' })));
    await assertFails(setDoc(ref('admin'), record('admin', { category: 'safety' })));
    await assertFails(setDoc(ref('admin'), record('admin', { level: 'high' })));
    await assertFails(setDoc(ref('admin'), record('tech')));
    await assertFails(setDoc(ref('admin', 'offline-1'), record('admin')));
    await assertFails(setDoc(ref('admin', 'ev5'), record('admin')));
  });

  test('not while the board still uploads', async () => {
    await live(Timestamp.now());
    await assertFails(setDoc(ref('admin'), record('admin')));
    const now = Timestamp.now();
    await live(now);
    await assertFails(setDoc(ref('admin', `offline-${now.toMillis()}`), record('admin', { occurredAt: now })));
  });

  test("an administrator cannot touch the board's own alarms this way", async () => {
    await seed((db) => setDoc(doc(db, `${LAB}/alerts/ev7`), { schema: 2, category: 'safety', stage: 'confirmed' }));
    await assertFails(updateDoc(ref('admin', 'ev7'), { stage: 'recovered' }));
  });

  test('the message keys: written by the board, read by administrators', async () => {
    const keys = (uid) => doc(as(uid), `${LAB}/private/senders`);
    const value = { emailService: 'a', whatsappToken: 'b', updatedAt: serverTimestamp() };
    await assertSucceeds(setDoc(keys('board'), value));
    await assertSucceeds(getDoc(keys('admin')));
    await assertFails(setDoc(keys('admin'), value));
    await assertFails(setDoc(keys('board'), { ...value, other: 'x' }));
    for (const uid of ['tech', 'lecturer', 'student', 'stranger']) await assertFails(getDoc(keys(uid)));
  });
});

describe('alarm message recipients (item 14)', () => {
  const ref = (uid) => doc(as(uid), `${LAB}/private/notify`);
  const list = (uid, extra = {}) => ({
    emailOn: true, whatsappOn: true,
    emails: ['a@example.test'], phones: ['60123456789'],
    people: { tech: { email: true, whatsapp: true } },
    updatedBy: people[uid].name, updatedAt: serverTimestamp(), ...extra,
  });

  test('only an administrator sets them; only they and the board read them', async () => {
    await assertSucceeds(setDoc(ref('admin'), list('admin')));
    await assertSucceeds(getDoc(ref('admin')));
    await assertSucceeds(getDoc(ref('board')));
    for (const uid of ['tech', 'lecturer', 'student']) {
      await assertFails(getDoc(ref(uid)));
      await assertFails(setDoc(ref(uid), list(uid)));
    }
    await assertFails(setDoc(ref('board'), list('board')));
    await assertFails(deleteDoc(ref('admin')));
  });

  test('at most ten of each, no other fields, real name and time', async () => {
    const six = ['1', '2', '3', '4', '5', '6', '7', '8', '9', '10', '11'];
    await assertFails(setDoc(ref('admin'), list('admin', { emails: six })));
    await assertFails(setDoc(ref('admin'), list('admin', { phones: six })));
    await assertFails(setDoc(ref('admin'), list('admin', { note: 'x' })));
    await assertFails(setDoc(ref('admin'), list('admin', { updatedBy: 'Someone' })));
    await assertFails(setDoc(ref('admin'), list('admin', { updatedAt: Timestamp.now() })));
    await assertFails(setDoc(doc(as('admin'), `${LAB}/private/other`), list('admin')));
  });

  test('the board writes what the services answered on the alarm', async () => {
    const alertPath = `${LAB}/alerts/ev9`;
    await seed((db) => setDoc(doc(db, alertPath), {
      schema: 2, category: 'safety', title: 'Smoke', stage: 'confirmed', receivedAt: Timestamp.now(),
    }));
    await assertSucceeds(updateDoc(doc(as('board'), alertPath),
      { notify: { email: 'accepted', whatsapp: 'failed' } }));
    await assertFails(updateDoc(doc(as('tech'), alertPath), { notify: { email: 'accepted' } }));
  });
});

describe('semester dates', () => {
  const ref = (uid) => doc(as(uid), `${LAB}/settings/lab`);

  test('an administrator sets them as dates, or clears them', async () => {
    await assertSucceeds(setDoc(ref('admin'), { semesterFrom: '2026-09-01', semesterTo: '2026-12-20' }));
    await assertSucceeds(setDoc(ref('admin'), { semesterFrom: null, semesterTo: null }));
    await assertFails(setDoc(ref('admin'), { semesterFrom: 'next Monday' }));
    await assertFails(setDoc(ref('tech'), { semesterFrom: '2026-09-01' }));
  });

  test('an administrator cancels any class; a lecturer only their own', async () => {
    // The semester as stored: one class each for Lee and for someone else.
    const mine = { day: 0, id: 'class-1', subject: 'Circuits', start: '09:00', end: '11:00',
      lecturer: 'Lee Lecturer', room: 'B-03', group: null, enrolled: null, code: null, weeks: 'every' };
    const theirs = { ...mine, id: 'class-2', lecturer: 'Dr. Other' };
    await seed((db) => setDoc(doc(db, `${LAB}/semesters/s1`),
      { name: 'S1', from: '2026-09-01', to: '2026-12-31', entries: [mine, theirs] }));
    const cancel = (entry, by, extra = {}) => ({
      date: '2026-12-02', ids: [entry.id],
      classes: { [entry.id]: { reason: 'Leave', by } },
      proof: { semester: 's1', entry }, ...extra,
    });
    await assertSucceeds(setDoc(doc(as('admin'), `${LAB}/timetable/cancel-2026-12-02`),
      { date: '2026-12-02', ids: ['class-2'], classes: { 'class-2': { reason: 'Leave', by: 'Ada Admin' } } }));
    // Lee cancels their own class, signed with their name.
    await assertSucceeds(setDoc(doc(as('lecturer'), `${LAB}/timetable/cancel-2026-12-05`),
      cancel(mine, 'Lee Lecturer', { date: '2026-12-05' })));
    // Not someone else's, even with a made-up lecturer on the proof.
    await assertFails(setDoc(doc(as('lecturer'), `${LAB}/timetable/cancel-2026-12-06`),
      cancel(theirs, 'Lee Lecturer')));
    await assertFails(setDoc(doc(as('lecturer'), `${LAB}/timetable/cancel-2026-12-06`),
      cancel({ ...theirs, lecturer: 'Lee Lecturer' }, 'Lee Lecturer')));
    // Not by slipping another class into the list the board reads.
    await assertFails(setDoc(doc(as('lecturer'), `${LAB}/timetable/cancel-2026-12-07`),
      cancel(mine, 'Lee Lecturer', { ids: ['class-1', 'class-2'] })));
    // Not signed as somebody else.
    await assertFails(setDoc(doc(as('lecturer'), `${LAB}/timetable/cancel-2026-12-08`),
      cancel(mine, 'Ada Admin')));
    // Technicians and students cancel no classes; nobody else's week.
    await assertFails(setDoc(doc(as('tech'), `${LAB}/timetable/cancel-2026-12-04`),
      cancel(mine, 'Tom Tech')));
    await assertFails(setDoc(doc(as('student'), `${LAB}/timetable/cancel-2026-12-06`),
      cancel(mine, 'Sam Student')));
    await assertFails(setDoc(doc(as('lecturer'), `${LAB}/timetable/week`), { entries: [] }));
    // Lee puts their class back on.
    await assertSucceeds(setDoc(doc(as('lecturer'), `${LAB}/timetable/cancel-2026-12-05`),
      { date: '2026-12-05', ids: [], classes: {}, proof: { semester: 's1', entry: mine } }));
    // Lee cannot put back someone else's on a day the administrator cancelled.
    await assertFails(setDoc(doc(as('lecturer'), `${LAB}/timetable/cancel-2026-12-02`),
      { date: '2026-12-02', ids: [], classes: {}, proof: { semester: 's1', entry: theirs } }));
    await assertSucceeds(getDoc(doc(as('board'), `${LAB}/timetable/cancel-2026-12-02`)));
  });
});

describe('students and the camera', () => {
  test('staff and lecturers see the photo; students do not', async () => {
    await seed((db) => setDoc(doc(db, `${LAB}/camera/latest`), { width: 640 }));
    await assertSucceeds(getDoc(doc(as('tech'), `${LAB}/camera/latest`)));
    await assertSucceeds(getDoc(doc(as('lecturer'), `${LAB}/camera/latest`)));
    await assertFails(getDoc(doc(as('student'), `${LAB}/camera/latest`)));
  });
});

describe('the day in numbers', () => {
  const path = `${LAB}/dailyStats/2026-11-30`;
  const stats = { date: '2026-11-30', minutes: 10, tempSum: 260, tempMax: 27, updatedAt: serverTimestamp() };

  test('only the board writes; staff and lecturers read, students do not', async () => {
    await assertSucceeds(setDoc(doc(as('board'), path), stats));
    await assertFails(setDoc(doc(as('admin'), path), stats));
    await assertFails(setDoc(doc(as('board'), path), { ...stats, note: 'x' }));
    await assertFails(setDoc(doc(as('board'), path), { ...stats, date: '2026-11-29' }));
    await assertSucceeds(getDoc(doc(as('tech'), path)));
    await assertSucceeds(getDoc(doc(as('lecturer'), path)));
    await assertFails(getDoc(doc(as('student'), path)));
  });
});

describe('messages to one person (booking cancelled)', () => {
  const path = `${LAB}/outbox/c-b123-660`;
  const message = (uid, extra = {}) => ({
    kind: 'bookingCancelled', toEmail: 'sam@example.test', toPhone: '60123456789',
    subject: 'Booking cancelled: B03', text: 'Your booking was cancelled. Reason: Repairs.',
    byId: uid, status: 'waiting', createdAt: serverTimestamp(), ...extra,
  });

  test('only an administrator writes one; only they and the board read it', async () => {
    for (const uid of ['tech', 'lecturer', 'student', 'board']) {
      await assertFails(setDoc(doc(as(uid), path), message(uid)));
    }
    await assertSucceeds(setDoc(doc(as('admin'), path), message('admin')));
    await assertSucceeds(getDoc(doc(as('board'), path)));
    for (const uid of ['tech', 'lecturer', 'student']) {
      await assertFails(getDoc(doc(as(uid), path)));
    }
    await assertFails(deleteDoc(doc(as('admin'), path)));
  });

  test('what the board can hold, and someone to send it to', async () => {
    const ref = doc(as('admin'), `${LAB}/outbox/c-x`);
    await assertFails(setDoc(ref, message('admin', { text: 'x'.repeat(301) })));
    await assertFails(setDoc(ref, message('admin', { toEmail: '', toPhone: '' })));
    await assertFails(setDoc(ref, message('admin', { toPhone: '+60 12' })));
    await assertFails(setDoc(ref, message('admin', { kind: 'other' })));
    await assertFails(setDoc(ref, message('admin', { status: 'sent' })));
    await assertFails(setDoc(ref, message('admin', { byId: 'student' })));
    await assertFails(setDoc(ref, message('admin', { extra: 1 })));
  });

  test('the board says how it went, and nothing else', async () => {
    await seed((db) => setDoc(doc(db, path), { ...message('admin'), createdAt: Timestamp.now() }));
    await assertSucceeds(updateDoc(doc(as('board'), path),
      { status: 'sent', email: 'accepted', whatsapp: 'failed', sentAt: serverTimestamp() }));
    await assertFails(updateDoc(doc(as('board'), path), { text: 'Changed' }));
    await assertFails(updateDoc(doc(as('board'), path), { status: 'waiting' }));
    await assertFails(updateDoc(doc(as('admin'), path), { status: 'sent' }));
  });
});

describe('semesters, each with its own timetable', () => {
  const sem = (extra = {}) => ({
    name: 'Semester 2, 2026/27', from: '2027-01-04', to: '2027-05-01',
    entries: [{ day: 0, id: 'c1', subject: 'Robotics', start: '9:00 AM', end: '11:00 AM' }],
    updatedAt: serverTimestamp(), ...extra,
  });

  test('an administrator adds and deletes one; everyone reads them', async () => {
    await assertSucceeds(setDoc(doc(as('admin'), `${LAB}/semesters/s2`), sem()));
    for (const uid of ['tech', 'lecturer', 'student', 'board']) {
      await assertSucceeds(getDoc(doc(as(uid), `${LAB}/semesters/s2`)));
      await assertFails(setDoc(doc(as(uid), `${LAB}/semesters/s3`), sem()));
    }
    await assertFails(deleteDoc(doc(as('tech'), `${LAB}/semesters/s2`)));
    await assertSucceeds(deleteDoc(doc(as('admin'), `${LAB}/semesters/s2`)));
  });

  test('real days in order, a name, nothing else', async () => {
    const ref = doc(as('admin'), `${LAB}/semesters/s4`);
    await assertFails(setDoc(ref, sem({ from: '2027-05-02' })));
    await assertFails(setDoc(ref, sem({ to: 'May' })));
    await assertFails(setDoc(ref, sem({ name: '' })));
    await assertFails(setDoc(ref, sem({ note: 'x' })));
    await assertFails(setDoc(ref, sem({ updatedAt: Timestamp.now() })));
  });
});

describe('every alarm keeps its photo', () => {
  const path = `${LAB}/alarmPhotos/evt-1`;
  const photo = (extra = {}) => ({ jpeg: 'x', width: 640, height: 480, capturedAt: serverTimestamp(), eventId: 'evt-1', ...extra });

  test('only the board writes it, under its own event', async () => {
    await assertSucceeds(setDoc(doc(as('board'), path), photo()));
    await assertFails(setDoc(doc(as('board'), `${LAB}/alarmPhotos/evt-2`), photo()));
    await assertFails(setDoc(doc(as('board'), path), photo({ note: 'x' })));
    await assertFails(setDoc(doc(as('admin'), `${LAB}/alarmPhotos/evt-3`), photo({ eventId: 'evt-3' })));
  });

  test('administrators and staff see it; students do not', async () => {
    await seed((db) => setDoc(doc(db, path), { ...photo(), capturedAt: Timestamp.now() }));
    await assertSucceeds(getDoc(doc(as('admin'), path)));
    await assertSucceeds(getDoc(doc(as('lecturer'), path)));
    await assertFails(getDoc(doc(as('student'), path)));
  });
});

describe('closed days', () => {
  const holiday = (extra = {}) => ({
    name: 'Deepavali', from: '2026-11-08', to: '2026-11-09',
    updatedAt: serverTimestamp(), ...extra,
  });

  test('an administrator adds and deletes them; everyone, the board too, reads them', async () => {
    await assertSucceeds(setDoc(doc(as('admin'), `${LAB}/holidays/h1`), holiday()));
    for (const uid of ['tech', 'lecturer', 'student', 'board']) {
      await assertSucceeds(getDoc(doc(as(uid), `${LAB}/holidays/h1`)));
      await assertFails(setDoc(doc(as(uid), `${LAB}/holidays/h2`), holiday()));
    }
    await assertFails(deleteDoc(doc(as('lecturer'), `${LAB}/holidays/h1`)));
    await assertSucceeds(deleteDoc(doc(as('admin'), `${LAB}/holidays/h1`)));
  });

  test('real days in order, a short name, nothing else', async () => {
    const ref = doc(as('admin'), `${LAB}/holidays/h3`);
    await assertFails(setDoc(ref, holiday({ from: '2026-11-10' })));
    await assertFails(setDoc(ref, holiday({ to: 'Monday' })));
    await assertFails(setDoc(ref, holiday({ name: '' })));
    await assertFails(setDoc(ref, holiday({ name: 'x'.repeat(41) })));
    await assertFails(setDoc(ref, holiday({ note: 'x' })));
  });

  test('weekdays always closed are a short list in the settings', async () => {
    const ref = doc(as('admin'), `${LAB}/settings/lab`);
    await assertSucceeds(setDoc(ref, { closedWeekdays: [5, 6] }, { merge: true }));
    await assertFails(setDoc(ref, { closedWeekdays: 'weekend' }, { merge: true }));
    await assertFails(setDoc(ref, { closedWeekdays: [0, 1, 2, 3, 4, 5, 6, 0] }, { merge: true }));
    await assertFails(setDoc(doc(as('lecturer'), `${LAB}/settings/lab`), { closedWeekdays: [6] }, { merge: true }));
  });
});

describe('a problem fixed, with what was done and a photo', () => {
  beforeEach(() => seed((db) => setDoc(doc(db, `${LAB}/health/h9`), {
    status: 'open', source: 'user', note: 'Lamp out', byId: 'student', byName: 'Sam Student', createdAt: Timestamp.now(),
  })));
  const png = () => Bytes.fromUint8Array(new Uint8Array([1, 2, 3]));

  test('the administrator adds a note and an after photo', async () => {
    const db = as('admin');
    const w = writeBatch(db);
    w.update(doc(db, `${LAB}/health/h9`), {
      status: 'fixed', fixedBy: 'Ada Admin', fixedAt: serverTimestamp(),
      fixNote: 'Replaced the bulb', hasFixPhoto: true,
    });
    w.set(doc(db, `${LAB}/health/h9/photo/after`), { png: png(), byId: 'admin' });
    await assertSucceeds(w.commit());
    await assertSucceeds(getDoc(doc(as('student'), `${LAB}/health/h9/photo/after`)));
  });

  test('only who repairs adds an after photo, and the note stays short', async () => {
    await assertFails(setDoc(doc(as('student'), `${LAB}/health/h9/photo/after`), { png: png(), byId: 'student' }));
    await assertFails(setDoc(doc(as('lecturer'), `${LAB}/health/h9/photo/after`), { png: png(), byId: 'lecturer' }));
    await assertSucceeds(setDoc(doc(as('tech'), `${LAB}/health/h9/photo/after`), { png: png(), byId: 'tech' }));
    await assertFails(updateDoc(doc(as('admin'), `${LAB}/health/h9`), {
      status: 'fixed', fixedBy: 'Ada Admin', fixedAt: serverTimestamp(), fixNote: 'x'.repeat(301),
    }));
  });

  // 2026-12-21: wrong records (a false report from the board) can go.
  test('only an administrator deletes a record, with its photos', async () => {
    await seed((db) => setDoc(doc(db, `${LAB}/health/h9/photo/main`), { png: png(), byId: 'student' }));
    for (const who of ['student', 'lecturer', 'tech', 'board']) {
      await assertFails(deleteDoc(doc(as(who), `${LAB}/health/h9`)));
      await assertFails(deleteDoc(doc(as(who), `${LAB}/health/h9/photo/main`)));
    }
    const db = as('admin');
    const w = writeBatch(db);
    w.delete(doc(db, `${LAB}/health/h9/photo/main`));
    w.delete(doc(db, `${LAB}/health/h9/photo/after`));
    w.delete(doc(db, `${LAB}/health/h9`));
    await assertSucceeds(w.commit());
  });
});

describe('own profile', () => {
  test('anyone changes their own phone to a Malaysian mobile, or none', async () => {
    await assertSucceeds(updateDoc(doc(as('student'), 'users/student'), { phone: '60123456789' }));
    await assertSucceeds(updateDoc(doc(as('lecturer'), 'users/lecturer'), { phone: '601123456789' }));
    await assertSucceeds(updateDoc(doc(as('student'), 'users/student'), { phone: '' }));
    await assertFails(updateDoc(doc(as('student'), 'users/student'), { phone: '6531234567' }));
    await assertFails(updateDoc(doc(as('student'), 'users/student'), { phone: '0123456789' }));
  });

  test('anyone keeps the list of cancellations they were told about', async () => {
    await assertSucceeds(updateDoc(doc(as('student'), 'users/student'), { seenNotices: ['b1/600'] }));
    await assertFails(updateDoc(doc(as('student'), 'users/student'), { seenNotices: Array(51).fill('x') }));
    await assertFails(updateDoc(doc(as('student'), 'users/other'), { seenNotices: ['b1/600'] }));
  });

  test('nobody changes their own role, name or email, or anyone else', async () => {
    await assertFails(updateDoc(doc(as('student'), 'users/student'), { role: 'administrator' }));
    await assertFails(updateDoc(doc(as('student'), 'users/student'), { email: 'new@example.test' }));
    await assertFails(updateDoc(doc(as('student'), 'users/student'), { name: 'Someone' }));
    await assertFails(updateDoc(doc(as('student'), 'users/other'), { phone: '60123456789' }));
  });

  test('a profile photo: own, small, seen by people signed in', async () => {
    const jpeg = (n) => Bytes.fromUint8Array(new Uint8Array(n));
    await assertSucceeds(setDoc(doc(as('student'), 'avatars/student'), { jpeg: jpeg(1000), updatedAt: serverTimestamp() }));
    await assertSucceeds(getDoc(doc(as('lecturer'), 'avatars/student')));
    await assertFails(setDoc(doc(as('student'), 'avatars/other'), { jpeg: jpeg(1000), updatedAt: serverTimestamp() }));
    await assertFails(setDoc(doc(as('student'), 'avatars/student'), { jpeg: jpeg(160000), updatedAt: serverTimestamp() }));
    await assertFails(setDoc(doc(as('student'), 'avatars/student'), { jpeg: jpeg(10), updatedAt: serverTimestamp(), note: 'x' }));
    await assertFails(getDoc(doc(as('stranger'), 'avatars/student')));
  });
});
