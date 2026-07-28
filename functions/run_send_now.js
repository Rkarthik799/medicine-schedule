const admin = require('firebase-admin');

admin.initializeApp();
const db = admin.firestore();

async function run() {
  console.log('Looking for unsent notification_jobs...');
  const jobsSnap = await db.collection('notification_jobs').where('sent', '==', false).get();
  console.log('Found', jobsSnap.size, 'jobs');
  if (jobsSnap.empty) return;

  const tokensCache = {};
  for (const jobDoc of jobsSnap.docs) {
    const job = jobDoc.data();
    const uid = job.uid;

    if (!tokensCache[uid]) {
      const tokensSnap = await db.collection('users').doc(uid).collection('fcmTokens').get();
      tokensCache[uid] = tokensSnap.docs.map(d => d.id);
    }

    const tokens = tokensCache[uid] || [];
    if (tokens.length === 0) {
      console.log('No tokens for user', uid, 'marking job', jobDoc.id, 'sent:no_tokens');
      await jobDoc.ref.update({ sent: true, sentAt: admin.firestore.FieldValue.serverTimestamp(), note: 'no_tokens' });
      continue;
    }

    const ttlSeconds = 24 * 60 * 60;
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
        notification: { channelId: 'medicine_channel_v2' },
      },
      apns: { headers: { 'apns-expiration': String(apnsExpiration) } },
    };

    try {
      const response = await admin.messaging().sendMulticast(message);
      console.log('Sent', response.successCount, 'failed', response.failureCount, 'for job', jobDoc.id);
      await jobDoc.ref.update({ sent: true, sentAt: admin.firestore.FieldValue.serverTimestamp() });
    } catch (err) {
      console.error('FCM send error for job', jobDoc.id, err);
      await jobDoc.ref.update({ error: String(err), lastAttempt: admin.firestore.FieldValue.serverTimestamp() });
    }
  }
}

run().then(() => {
  console.log('Done');
  process.exit(0);
}).catch((err) => {
  console.error('Unexpected error', err);
  process.exit(2);
});
