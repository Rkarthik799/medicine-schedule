'use strict';

const crypto = require('node:crypto');
const {initializeApp} = require('firebase-admin/app');
const {getFirestore, FieldValue, Timestamp} = require('firebase-admin/firestore');
const {getMessaging} = require('firebase-admin/messaging');
const {logger} = require('firebase-functions');
const {onDocumentWritten} = require('firebase-functions/v2/firestore');
const {onSchedule} = require('firebase-functions/v2/scheduler');
const {
  advanceRun,
  buildScheduleSlots,
  nextRunAfter,
  occurrenceKey,
  resolveTimezone,
} = require('./scheduling');

initializeApp();
const db = getFirestore();
const messaging = getMessaging();
const schedules = db.collection('notification_schedules');
const fieldValue = FieldValue;
const timestamp = Timestamp;

const DUE_BATCH_SIZE = 100;
const LEASE_MILLISECONDS = 50 * 1000;
const MESSAGE_TTL_MILLISECONDS = 55 * 1000;
const INVALID_TOKEN_CODES = new Set([
  'messaging/invalid-registration-token',
  'messaging/registration-token-not-registered',
]);

async function synchronizeMedicineSchedules(change, context) {
  const {uid, mid} = context.params;
  const sourcePath = `users/${uid}/medicines/${mid}`;
  const existing = await schedules.where('sourcePath', '==', sourcePath).get();
  const after = change.after.exists ? change.after.data() : null;
  const batch = db.batch();

  if (!after) {
    existing.docs.forEach((doc) => batch.delete(doc.ref));
    await batch.commit();
    return null;
  }

  const user = (await db.doc(`users/${uid}`).get()).data() || {};
  const timezone = resolveTimezone(after, user);
  const slots = buildScheduleSlots(uid, mid, after, timezone);
  const desiredIds = new Set(slots.map((slot) => slot.id));
  const now = new Date();

  existing.docs
    .filter((doc) => !desiredIds.has(doc.id))
    .forEach((doc) => batch.delete(doc.ref));

  slots.forEach((slot) => {
    const nextRunAt = nextRunAfter(slot, now);
    batch.set(schedules.doc(slot.id), {
      active: true,
      uid,
      medicineId: mid,
      sourcePath,
      timezone: slot.timezone,
      time: slot.time,
      recurrence: slot.recurrence,
      notificationId: slot.notificationId,
      medicineName: String(after.name || ''),
      dosage: String(after.dosage || ''),
      nextRunAt: timestamp.fromDate(nextRunAt),
      updatedAt: fieldValue.serverTimestamp(),
      leaseId: fieldValue.delete(),
      leaseUntil: fieldValue.delete(),
    }, {merge: true});
  });

  await batch.commit();
  return null;
}

exports.synchronizeMedicineSchedules = onDocumentWritten(
  'users/{uid}/medicines/{mid}',
  async (event) => synchronizeMedicineSchedules(event.data, event),
);

async function claimSchedule(ref, now) {
  const leaseId = crypto.randomUUID();
  return db.runTransaction(async (transaction) => {
    const snapshot = await transaction.get(ref);
    if (!snapshot.exists) {return null;}
    const schedule = snapshot.data();
    const nextRunAt = schedule.nextRunAt && schedule.nextRunAt.toDate();
    const leaseUntil = schedule.leaseUntil && schedule.leaseUntil.toDate();
    if (
      schedule.active !== true ||
      !nextRunAt ||
      nextRunAt.getTime() > now.getTime() ||
      (leaseUntil && leaseUntil.getTime() > now.getTime())
    ) {
      return null;
    }

    const key = occurrenceKey(snapshot.id, nextRunAt);
    const slot = {
      timezone: schedule.timezone,
      time: schedule.time,
      recurrence: schedule.recurrence,
    };
    if (schedule.lastCompletedOccurrenceKey === key) {
      const following = advanceRun(slot, nextRunAt, now);
      transaction.update(ref, {
        nextRunAt: timestamp.fromDate(following),
        leaseId: fieldValue.delete(),
        leaseUntil: fieldValue.delete(),
      });
      return null;
    }

    transaction.update(ref, {
      leaseId,
      leaseUntil: timestamp.fromMillis(now.getTime() + LEASE_MILLISECONDS),
      claimedOccurrenceKey: key,
      lastAttemptAt: fieldValue.serverTimestamp(),
      attemptCount: fieldValue.increment(1),
    });
    return {...schedule, id: snapshot.id, leaseId, occurrenceKey: key, nextRunAt};
  });
}

async function finishOccurrence(ref, claim, outcome, now) {
  await db.runTransaction(async (transaction) => {
    const snapshot = await transaction.get(ref);
    if (!snapshot.exists || snapshot.get('leaseId') !== claim.leaseId) {return;}
    const current = snapshot.data();
    const following = advanceRun({
      timezone: current.timezone,
      time: current.time,
      recurrence: current.recurrence,
    }, claim.nextRunAt, now);
    transaction.update(ref, {
      nextRunAt: timestamp.fromDate(following),
      lastCompletedOccurrenceKey: claim.occurrenceKey,
      lastOutcome: outcome,
      lastCompletedAt: fieldValue.serverTimestamp(),
      leaseId: fieldValue.delete(),
      leaseUntil: fieldValue.delete(),
      lastError: fieldValue.delete(),
    });
  });
}

async function releaseForRetry(ref, claim, error) {
  await db.runTransaction(async (transaction) => {
    const snapshot = await transaction.get(ref);
    if (!snapshot.exists || snapshot.get('leaseId') !== claim.leaseId) {return;}
    transaction.update(ref, {
      leaseId: fieldValue.delete(),
      leaseUntil: fieldValue.delete(),
      lastOutcome: 'transient_error',
      lastError: String(error).slice(0, 1000),
    });
  });
}

async function loadTokens(uid) {
  const snapshot = await db
    .collection('users').doc(uid).collection('fcmTokens').get();
  return snapshot.docs.map((doc) => ({
    ref: doc.ref,
    token: String(doc.get('token') || doc.id),
  })).filter(({token}) => token.length > 0);
}

async function pruneInvalidTokens(tokenRecords, responses) {
  const invalidRefs = [];
  responses.forEach((response, index) => {
    const code = response.error && response.error.code;
    if (!response.success && INVALID_TOKEN_CODES.has(code)) {
      invalidRefs.push(tokenRecords[index].ref);
    }
  });
  if (invalidRefs.length === 0) {return;}
  const batch = db.batch();
  invalidRefs.forEach((ref) => batch.delete(ref));
  await batch.commit();
}

async function deliverClaim(ref, claim) {
  const tokenRecords = await loadTokens(claim.uid);
  if (tokenRecords.length === 0) {
    await finishOccurrence(ref, claim, 'no_tokens', new Date());
    return;
  }

  const ttlSeconds = Math.floor(MESSAGE_TTL_MILLISECONDS / 1000);
  const message = {
    tokens: tokenRecords.map(({token}) => token),
    data: {
      type: 'medicine_reminder',
      notificationId: String(claim.notificationId),
      occurrenceId: claim.occurrenceKey,
      medicineId: String(claim.medicineId),
      medicineName: String(claim.medicineName || 'Medicine'),
      dosage: String(claim.dosage || ''),
      hour: String(claim.time.hour),
      minute: String(claim.time.minute),
      timeZone: String(claim.timezone),
      weekDay: claim.recurrence.type === 'weekly' ?
        String(claim.recurrence.weekDays[0]) :
        '',
      scheduleId: claim.id,
      scheduledAt: claim.nextRunAt.toISOString(),
      title: 'Time to take your medicine 💊',
      body: `Medicine: ${claim.medicineName} Dosage: ${claim.dosage}`,
    },
    android: {
      priority: 'high',
      ttl: MESSAGE_TTL_MILLISECONDS,
    },
    apns: {
      headers: {
        'apns-push-type': 'background',
        'apns-expiration': String(Math.floor(Date.now() / 1000) + ttlSeconds),
        'apns-priority': '5',
      },
      payload: {aps: {'content-available': 1}},
    },
  };

  try {
    const response = await messaging.sendEachForMulticast(message);
    await pruneInvalidTokens(tokenRecords, response.responses);
    const transientFailures = response.responses.filter((result) =>
      !result.success &&
      !INVALID_TOKEN_CODES.has(result.error && result.error.code),
    ).length;
    if (response.successCount === 0 && transientFailures > 0) {
      await releaseForRetry(ref, claim, 'All usable token sends failed');
      return;
    }
    const outcome = response.successCount > 0 ? 'sent' : 'invalid_tokens';
    await finishOccurrence(ref, claim, outcome, new Date());
  } catch (error) {
    logger.error('FCM multicast failed', {
      scheduleId: claim.id,
      error: String(error),
    });
    await releaseForRetry(ref, claim, error);
  }
}

exports.sendScheduledNotifications = onSchedule(
  'every 1 minutes',
  async () => {
    const now = new Date();
    const due = await schedules
      .where('active', '==', true)
      .where('nextRunAt', '<=', timestamp.fromDate(now))
      .orderBy('nextRunAt')
      .limit(DUE_BATCH_SIZE)
      .get();

    const claims = await Promise.all(
      due.docs.map(async (doc) => ({ref: doc.ref, claim: await claimSchedule(doc.ref, now)})),
    );
    await Promise.all(
      claims.filter(({claim}) => claim).map(({ref, claim}) => deliverClaim(ref, claim)),
    );
  },
);
