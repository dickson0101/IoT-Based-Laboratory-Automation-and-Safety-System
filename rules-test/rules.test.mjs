// Checks firestore.rules on the Firestore emulator (project demo-smartlab:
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
  tech: { name: 'Tom Tech', role: 'technician' },
  lecturer: { name: 'Lee Lecturer', role: 'viewer' },
  student: { name: 'Sam Student', role: 'student' },
  other: { name: 'Olivia Other', role: 'student' },
  board: { name: 'Lab board', role: 'device' },
};

let env;

before(async () => {
  env = await initializeTestEnvironment({
    projectId: 'demo-smartlab',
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

/** giveBooking: part of a booking goes to a lecturer, the rest gets a new id. */
function giveBooking(db, { original, gift, tail, byName }) {
  return runTransaction(db, async (tx) => {
    for (const slot of [...gift.slots, ...(tail?.slots ?? [])]) {
      await tx.get(doc(db, `${LAB}/bookings/${original.date}_${slot}`));
    }
    const counted = (await tx.get(usageRef(db, original))).exists();
    writeBooking(db, tx, gift, byName);
    if (tail) writeBooking(db, tx, tail, byName);
    tx.update(doc(db, `${LAB}/bookingRecords/${original.id}`), {
      changes: arrayUnion(
        { kind: 'moved', start: gift.start, end: gift.end, byName, reason: 'Urgent class', toName: gift.byName },
        ...(tail ? [{ kind: 'split', start: tail.start, end: tail.end, byName, reason: '', toName: '' }] : []),
      ),
    });
    if (counted) tx.update(usageRef(db, original), { slots: arrayRemove(...gift.slots) });
    tx.set(usageRef(db, gift), { date: gift.date, byId: gift.byId, slots: arrayUnion(...gift.slots) }, { merge: true });
  });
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
  });

  test('the app saves a profile with a merge, as saveUser does', async () => {
    await assertSucceeds(setDoc(doc(as('admin'), 'users/lecturer'),
      { name: 'Lee L.', email: 'lecturer@example.test', role: 'viewer', phone: '012' }, { merge: true }));
  });

  test('an administrator cannot delete their own profile, but can delete others', async () => {
    await assertFails(deleteDoc(doc(as('admin'), 'users/admin')));
    await assertSucceeds(deleteDoc(doc(as('admin'), 'users/other')));
  });

  test('students and lecturers cannot list everybody', async () => {
    await assertSucceeds(getDoc(doc(as('tech'), 'users/student')));
    await assertFails(getDoc(doc(as('student'), 'users/admin')));
  });
});

describe('the board', () => {
  test('writes status, readings, camera and attendance with server time', async () => {
    const db = as('board');
    await assertSucceeds(setDoc(doc(db, `${LAB}/status/live`), { schema: 2, updatedAt: serverTimestamp() }));
    await assertSucceeds(setDoc(doc(db, `${LAB}/readings/r1`), { smokeMilliVolts: 550, receivedAt: serverTimestamp() }));
    await assertSucceeds(setDoc(doc(db, `${LAB}/camera/latest`), { jpeg: 'x' }));
    await assertSucceeds(setDoc(doc(db, `${LAB}/attendance/a1`), { result: 'noShow', receivedAt: serverTimestamp() }));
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

  test('staff switch a light; lecturers and students cannot', async () => {
    await assertSucceeds(send('tech', 'slot1', { id: 'a', mode: 'manual', on: true }));
    await assertSucceeds(send('admin', 'allAuto', { id: 'b' }));
    await assertFails(send('lecturer', 'slot1', { id: 'c', mode: 'manual', on: true }));
    await assertFails(send('student', 'slot2', { id: 'd', mode: 'manual', on: false }));
  });

  test('a command cannot carry somebody else as sender', async () => {
    await assertFails(setDoc(doc(as('tech'), `${LAB}/control/commands`),
      { slot1: { id: 'e', mode: 'manual', on: true, by: 'admin', at: serverTimestamp() } }, { mergeFields: ['slot1'] }));
  });

  test('a room check carries the real name', async () => {
    await assertSucceeds(send('tech', 'roomCheck', { id: 'f', eventId: 'ev', outcome: 'false', byName: 'Tom Tech' }));
    await assertFails(send('tech', 'roomCheck', { id: 'g', eventId: 'ev', outcome: 'false', byName: 'Ada Admin' }));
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
  });

  test('staff take it once; a lecturer cannot', async () => {
    await assertFails(acknowledge('lecturer'));
    await assertSucceeds(acknowledge('tech'));
    await assertFails(acknowledge('admin'));
  });

  test('staff write the report; nobody deletes', async () => {
    await assertSucceeds(updateDoc(doc(as('tech'), alertPath), { report: 'Burnt toast' }));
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
    await assertFails(setDoc(ref('admin'), { smokeAlarmMv: 5000 }, { merge: true }));
    await assertFails(setDoc(ref('admin'), { smokeAlarmMv: 800 }, { merge: true }));
    await assertFails(setDoc(ref('admin'), { heatAlarmC: 60 }, { merge: true }));
    await assertFails(setDoc(ref('admin'), { heatAlarmC: 40.5 }, { merge: true }));
    await assertFails(setDoc(ref('tech'), { smokeAlarmMv: 1500 }, { merge: true }));
  });

  test('devices need a real slot and kind', async () => {
    const ref = doc(as('admin'), `${LAB}/devices/front`);
    await assertSucceeds(setDoc(ref, { name: 'Front', kind: 'light', zone: 'front', slot: 2 }));
    await assertFails(setDoc(ref, { name: 'Front', kind: 'light', zone: 'front', slot: 6 }));
    await assertFails(setDoc(doc(as('tech'), `${LAB}/devices/x`), { name: 'X', kind: 'light', zone: '', slot: 5 }));
  });

  test('staff edit the timetable; lecturers cannot', async () => {
    await assertSucceeds(setDoc(doc(as('tech'), `${LAB}/timetable/week`), { entries: [], updatedAt: serverTimestamp() }));
    await assertFails(setDoc(doc(as('lecturer'), `${LAB}/timetable/week`), { entries: [] }));
  });
});

describe('problem reports', () => {
  test('a person reports with a photo; staff mark it fixed', async () => {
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
    await assertSucceeds(updateDoc(doc(as('tech'), `${LAB}/health/h1`), { status: 'fixed', fixedBy: 'Tom Tech', fixedAt: serverTimestamp() }));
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

  test('a lecturer and a technician have the same limit', async () => {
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

describe('no-show and late (O6)', () => {
  // A booking that began over 30 minutes ago and is still running.
  function running(id, by) {
    const slot = Math.floor(labMinuteNow() / 30);
    return booking(id, by, labDate(0), (slot - 1) * 30, (slot + 2) * 30);
  }
  const takeNow = (by) => {
    const slot = Math.floor(labMinuteNow() / 30);
    return booking(`t-${by}`, by, labDate(0), slot * 30, (slot + 1) * 30);
  };
  /** createBooking writing over a released half hour (replacing). */
  const takeOver = (db, b) => runTransaction(db, async (tx) => {
    await tx.get(usageRef(db, b));
    for (const slot of b.slots) await tx.get(doc(db, `${LAB}/bookings/${b.date}_${slot}`));
    tx.set(usageRef(db, b), { date: b.date, byId: b.byId, slots: b.slots });
    writeBooking(db, tx, b);
  });
  const attendance = (key, result, start) => seed((db) => setDoc(doc(db, `${LAB}/attendance/${key}`), {
    date: labDate(0), result, start, receivedAt: Timestamp.now(),
  }));

  test('after 30 minutes with nobody, someone else takes the rest', async (t) => {
    const minute = labMinuteNow();
    if (minute < 30 || minute > 1380) return t.skip('too close to midnight');
    const b = running('n-gone', 'student');
    await seedBooking(b);
    await attendance(`${b.date}_${b.id}`, 'notArrived', b.start);
    await assertSucceeds(takeOver(as('other'), takeNow('other')));
  });

  test('not before the 30 minutes are over', async (t) => {
    const minute = labMinuteNow();
    if (minute > 1380) return t.skip('too close to midnight');
    const slot = Math.floor(minute / 30);
    const b = booking('n-early', 'student', labDate(0), slot * 30, (slot + 2) * 30);
    await seedBooking(b);
    await attendance(`${b.date}_${b.id}`, 'notArrived', b.start);
    await assertFails(takeOver(as('other'), takeNow('other')));
  });

  test('late is not a no-show: once they arrived the time stays theirs', async (t) => {
    const minute = labMinuteNow();
    if (minute < 30 || minute > 1380) return t.skip('too close to midnight');
    const b = running('n-late', 'student');
    await seedBooking(b);
    await attendance(`${b.date}_${b.id}`, 'notArrived', b.start);
    await attendance(`${b.date}_${b.id}_arrived`, 'arrived', b.start);
    await assertFails(takeOver(as('other'), takeNow('other')));
  });

  test('without the board\'s record nobody can take it', async (t) => {
    const minute = labMinuteNow();
    if (minute < 30 || minute > 1380) return t.skip('too close to midnight');
    const b = running('n-none', 'student');
    await seedBooking(b);
    await assertFails(takeOver(as('other'), takeNow('other')));
  });

  test('the no-show\'s hours are not given back after it was taken', async (t) => {
    const minute = labMinuteNow();
    if (minute < 30 || minute > 1380) return t.skip('too close to midnight');
    const b = running('n-keep', 'student');
    await seedBooking(b);
    await attendance(`${b.date}_${b.id}`, 'notArrived', b.start);
    await assertSucceeds(takeOver(as('other'), takeNow('other')));
    const slot = Math.floor(minute / 30);
    await assertFails(updateDoc(usageRef(as('student'), b), { slots: arrayRemove(slot) }));
  });

  test('only an administrator excuses a no-show', async () => {
    const b = booking('n-excuse', 'student', labDate(-1), 600, 660);
    await seedBooking(b);
    const excuse = (uid) => updateDoc(doc(as(uid), `${LAB}/bookingRecords/${b.id}`),
      { excusedBy: people[uid].name, excusedAt: serverTimestamp() });
    await assertFails(excuse('tech'));
    await assertFails(excuse('student'));
    await assertSucceeds(excuse('admin'));
  });
});

describe('urgent lecturer (give to a lecturer)', () => {
  test('an administrator gives the middle hour to a lecturer; the rest gets a new id', async () => {
    const day = labDate(1);
    const original = booking('g-orig', 'student', day, 600, 720);
    await seedBooking(original);
    const gift = booking('g-gift', 'lecturer', day, 630, 690, 'Urgent class');
    const tail = booking('g-tail', 'student', day, 690, 720);
    await assertFails(giveBooking(as('tech'), { original, gift, tail, byName: 'Tom Tech' }));
    await assertSucceeds(giveBooking(as('admin'), { original, gift, tail, byName: 'Ada Admin' }));
    const half = await getDoc(doc(as('student'), `${LAB}/bookings/${day}_${21}`));
    if (half.data().byId !== 'lecturer') throw new Error('gift not written');
  });

  test('the student sees the reason on their own record', async () => {
    const day = labDate(1);
    const original = booking('g-see', 'student', day, 600, 660);
    await seedBooking(original);
    await giveBooking(as('admin'), { original, gift: booking('g-see2', 'lecturer', day, 600, 660), tail: null, byName: 'Ada Admin' });
    const record = await assertSucceeds(getDoc(doc(as('student'), `${LAB}/bookingRecords/g-see`)));
    if (record.data().changes[0].reason !== 'Urgent class') throw new Error('reason missing');
    await assertFails(getDoc(doc(as('other'), `${LAB}/bookingRecords/g-see`)));
  });
});

describe("today's note (A3)", () => {
  const note = (uid, extra = {}) => ({
    text: 'Quiet day yesterday. Two classes today.',
    stats: { classesToday: 2, alarmsYesterday: 0 },
    createdAt: serverTimestamp(), byId: uid, model: 'openai/gpt-oss-120b', ...extra,
  });
  const day = labDate();

  test('staff write it once, as saveInsightOnce does; everyone reads it', async () => {
    const db = as('tech');
    await assertSucceeds(runTransaction(db, async (tx) => {
      const ref = doc(db, `${LAB}/insights/${day}`);
      await tx.get(ref);
      tx.set(ref, note('tech'));
    }));
    await assertFails(setDoc(doc(as('admin'), `${LAB}/insights/${day}`), note('admin')));
    await assertFails(updateDoc(doc(as('tech'), `${LAB}/insights/${day}`), { text: 'Changed' }));
    await assertFails(deleteDoc(doc(as('admin'), `${LAB}/insights/${day}`)));
    await assertSucceeds(getDoc(doc(as('student'), `${LAB}/insights/${day}`)));
  });

  test('students, lecturers and the board cannot write it', async () => {
    for (const uid of ['student', 'lecturer', 'board']) {
      await assertFails(setDoc(doc(as(uid), `${LAB}/insights/${day}`), note(uid)));
    }
  });

  test('no other name, extra fields, empty or huge text, or a set time', async () => {
    const ref = (d = day) => doc(as('tech'), `${LAB}/insights/${d}`);
    await assertFails(setDoc(ref(), note('admin')));
    await assertFails(setDoc(ref(), note('tech', { score: 5 })));
    await assertFails(setDoc(ref(), note('tech', { text: '' })));
    await assertFails(setDoc(ref(), note('tech', { text: 'x'.repeat(1201) })));
    await assertFails(setDoc(ref(), note('tech', { createdAt: Timestamp.now() })));
    await assertFails(setDoc(ref('today'), note('tech')));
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

  test('staff cancel one class on one day in the timetable', async () => {
    const cancel = { date: '2026-12-02', ids: ['class-1'], classes: { 'class-1': { reason: 'Leave', by: 'Tom Tech' } } };
    await assertSucceeds(setDoc(doc(as('tech'), `${LAB}/timetable/cancel-2026-12-02`), cancel));
    await assertFails(setDoc(doc(as('lecturer'), `${LAB}/timetable/cancel-2026-12-03`), cancel));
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
