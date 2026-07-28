Cloud Functions for Medicine Scheduler

Overview
- `enqueueMedicine`: Firestore onCreate trigger for `users/{uid}/medicines/{mid}`. Creates `notification_jobs` entries for the next occurrence of each time.
- `sendScheduledNotifications`: Pub/Sub scheduled function (every minute) that reads due `notification_jobs` and sends FCM messages to tokens stored at `users/{uid}/fcmTokens`.

Deployment
1. cd functions
2. npm install
3. firebase deploy --only functions

Notes about message TTL
- The functions set a 24-hour TTL for FCM messages (`android.ttl` and APNs `apns-expiration`) so messages survive device offline windows. If you need a longer or shorter TTL, edit `functions/index.js` and redeploy.

Permissions & billing
- Scheduled functions require Cloud Scheduler / Pub/Sub which may require enabling billing on the Firebase project (Blaze plan).

Quick deploy commands
```bash
cd functions
npm install
firebase deploy --only functions
```

Client requirements
- The app must upload device FCM tokens to `users/{uid}/fcmTokens/{tokenId}`.
- Ensure Cloud Scheduler and Pub/Sub are enabled in the GCP project.
