const functions = require('firebase-functions');
const admin = require('firebase-admin');

admin.initializeApp();
const db = admin.firestore();

// Helper: compute next scheduled dates for a medicine
function computeScheduledDates(data, now) {
  const results = [];
  const times = data.times || [];
  const isDaily = data.isDaily !== false; // default true
  const weekDays = data.weekDays || []; // [1..7] Mon=1

  if (isDaily) {
    // schedule next 7 days for each time
    for (let d = 0; d < 7; d++) {
      const day = new Date(now);
      day.setDate(now.getDate() + d);
      times.forEach((t) => {
        const scheduled = new Date(day.getFullYear(), day.getMonth(), day.getDate(), t.hour, t.minute, 0);
        if (scheduled > now) results.push(scheduled);
      });
    }
  } else {
    // weekly: schedule next 4 occurrences for selected weekdays
    for (let k = 0; k < 28; k++) {
      const day = new Date(now);
      day.setDate(now.getDate() + k);
      const weekday = day.getDay(); // 0 Sun .. 6 Sat
      const weekday1 = weekday === 0 ? 7 : weekday; // convert to 1..7
      if (weekDays.includes(weekday1)) {
        times.forEach((t) => {
          const scheduled = new Date(day.getFullYear(), day.getMonth(), day.getDate(), t.hour, t.minute, 0);
          if (scheduled > now) results.push(scheduled);
        });
      }
    }
  }

  // sort and return
  results.sort((a, b) => a - b);
  return results;
}

// Create jobs for a medicine id (clears any existing jobs for that medicine first)
async function createJobsForMedicine(uid, mid, data) {
  const now = new Date();
  const dates = computeScheduledDates(data, now);

  // remove existing jobs for this medicine
  const existing = await db.collection('notification_jobs').where('medicineId', '==', mid).get();
  const batchDel = db.batch();
  existing.forEach((d) => batchDel.delete(d.ref));
  await batchDel.commit();

  // If the client provided a jobBaseId we will derive deterministic notification IDs
  const jobBaseId = data.jobBaseId || null;

  const batch = db.batch();
  console.log("Medicine:", data.name);
console.log("Times:", data.times);
console.log("Generated Dates:");
dates.forEach(d => console.log(d.toISOString()));
  dates.forEach((scheduled) => {
    // compute a deterministic integer notificationId when jobBaseId exists
    let notificationId = null;
    if (jobBaseId) {
      // compute a simple stable 32-bit id from jobBaseId + scheduled millis
      let base = 0;
      for (let i = 0; i < jobBaseId.length; i++) {
        base = (base * 31 + jobBaseId.charCodeAt(i)) & 0x7fffffff;
      }
      const millis = scheduled.getTime();
      notificationId = (base ^ (millis & 0xffffffff)) & 0x7fffffff;
    }

    const docId = notificationId ? String(notificationId) : undefined;
    const jobRef = docId ? db.collection('notification_jobs').doc(docId) : db.collection('notification_jobs').doc();
    batch.set(jobRef, {
      uid,
      medicineId: mid,
      title: `Time to take your medicine 💊`,
      body: `Medicine: ${data.name} Dosage: ${data.dosage || ''}`,
      scheduledAt: admin.firestore.Timestamp.fromDate(scheduled),
      notificationId: notificationId,
      sent: false,
      createdAt: admin.firestore.FieldValue.serverTimestamp(),
    });
  });
  await batch.commit();
}

// When a medicine doc is created, enqueue jobs
exports.enqueueMedicine = functions.firestore
  .document('users/{uid}/medicines/{mid}')
  .onCreate(async (snap, ctx) => {
    const data = snap.data();
    const uid = ctx.params.uid;
    if (!data) return null;
    await createJobsForMedicine(uid, ctx.params.mid, data);
    return null;
  });

// When a medicine doc is updated, recreate jobs
exports.updateMedicineJobs = functions.firestore
  .document('users/{uid}/medicines/{mid}')
  .onUpdate(async (change, ctx) => {
    const before = change.before.data();
    const after = change.after.data();
    const uid = ctx.params.uid;
    if (!after) return null;
    // If times or recurrence changed, recreate jobs
    await createJobsForMedicine(uid, ctx.params.mid, after);
    return null;
  });

// When a medicine doc is deleted, remove jobs
exports.deleteMedicineJobs = functions.firestore
  .document('users/{uid}/medicines/{mid}')
  .onDelete(async (snap, ctx) => {
    const mid = ctx.params.mid;
    const jobs = await db.collection('notification_jobs').where('medicineId', '==', mid).get();
    const batch = db.batch();
    jobs.forEach((d) => batch.delete(d.ref));
    await batch.commit();
    return null;
  });

// Scheduled function runs every minute and sends due notifications
exports.sendScheduledNotifications = functions.pubsub
  .schedule('every 1 minutes')
  .onRun(async (context) => {
    const now = admin.firestore.Timestamp.now();
    const jobsSnap = await db
  .collection("notification_jobs")
  .where("sent", "==", false)
  .get();

console.log("Current Time:", now.toDate());

jobsSnap.forEach((doc) => {
  const job = doc.data();

  console.log({
    id: doc.id,
    scheduledAt: job.scheduledAt.toDate().toISOString(),
    due: job.scheduledAt.toDate() <= now.toDate(),
  });
});
console.log("Current Time:", now.toDate().toISOString());
console.log("Jobs Found:", jobsSnap.size);

jobsSnap.forEach((doc) => {
  console.log("Job Data:", doc.data());
});
    if (jobsSnap.empty) return null;

    const tokensCache = {};
    const batch = db.batch();

    for (const jobDoc of jobsSnap.docs) {
      const job = jobDoc.data();
      const uid = job.uid;

      // Expect client to store FCM tokens at users/{uid}/fcmTokens/{tokenId}
      if (!tokensCache[uid]) {
        const tokensSnap = await db.collection('users').doc(uid).collection('fcmTokens').get();
        tokensCache[uid] = tokensSnap.docs.map(d => d.id);
      }

      const tokens = tokensCache[uid] || [];
      console.log("User UID:", uid);
console.log("FCM Tokens:", tokens);
      if (tokens.length === 0) {
        // mark as sent to avoid infinite retries, or you can keep it
        batch.update(jobDoc.ref, { sent: true, sentAt: admin.firestore.FieldValue.serverTimestamp(), note: 'no_tokens' });
        continue;
      }

      // Add TTL so messages survive device offline window (e.g., 24 hours)
      const ttlSeconds = 24 * 60 * 60; // 1 day
      const apnsExpiration = Math.floor(Date.now() / 1000) + ttlSeconds;

      const message = {
        notification: {
          title: job.title,
          body: job.body,
        },
        data: {
          notificationId: job.notificationId ? String(job.notificationId) : '',
          medicineId: job.medicineId || '',
          scheduledAt: job.scheduledAt ? job.scheduledAt.toDate().toISOString() : '',
        },
        tokens: tokens,
        android: {
          ttl: `${ttlSeconds}s`,
          priority: 'high',
          notification: {
            // match the app channel id
            channelId: 'medicine_channel_v2',
          },
        },
        apns: {
          headers: {
            // APNs expiration expects a unix epoch timestamp (seconds)
            'apns-expiration': String(apnsExpiration),
          },
        },
      };

      try {
        const response = await admin.messaging().sendMulticast(message);

console.log("FCM Success:", response.successCount);
console.log("FCM Failed:", response.failureCount);
        batch.update(jobDoc.ref, { sent: true, sentAt: admin.firestore.FieldValue.serverTimestamp() });
      } catch (err) {
        console.error('FCM send error', err);
        // keep job unsent for retry or mark with error
        batch.update(jobDoc.ref, { error: String(err), lastAttempt: admin.firestore.FieldValue.serverTimestamp() });
      }
    }

    await batch.commit();
    return null;
  });
