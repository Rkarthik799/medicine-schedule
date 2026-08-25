# Medicine Schedule

A Flutter medicine-reminder application with offline scheduling, Firebase Cloud
Messaging, and Android full-screen alarms.

## Features

- Daily and selected-weekday medicine schedules
- Local-first storage with Firestore synchronization
- Hybrid reminders:
  - FCM is preferred when the device is online
  - A recurring local notification fires as an offline fallback
  - Stable notification IDs and short-lived delivery receipts prevent duplicates
- Timezone and daylight-saving-aware recurrence
- Android full-screen alarm mode that works while the app is closed or locked
- Dismiss and configurable 1–30 minute snooze actions
- Five-second custom tone recording, looped for up to 30 seconds
- Default alarm sound when no recording is available
- Alarm restoration after reboot
- Email/password and anonymous Firebase Authentication
- Owner-scoped Firestore security rules

## Reminder modes

### Notification mode

Cloud Functions send a short-lived data-only FCM message at the scheduled time.
If it is not received, the device's recurring local notification provides the
fallback after 60 seconds.

### Android alarm mode

Android's native `AlarmManager` becomes the source of truth. It launches a
full-screen alarm activity, starts a foreground audio service, and displays
Dismiss and Snooze controls. FCM delivery is suppressed in this mode to prevent
duplicate alerts.

Full-screen alarm mode is Android-only. iOS continues to use actionable
notifications because iOS does not permit third-party apps to open an arbitrary
full-screen alarm while terminated.

## Project structure

```text
lib/
  models/                 Medicine and notification-slot models
  providers/              Medicine state, persistence, and scheduling
  screens/                Login, medicine, home, and settings UI
  services/               FCM, local notifications, alarms, and preferences
android/app/src/main/
  kotlin/.../              Native alarm scheduler, service, receivers, and UI
  res/raw/                 Default medicine alarm sound
functions/
  index.js                 Firestore triggers and scheduled FCM sender
  scheduling.js            Timezone-aware server recurrence logic
firestore.rules            Owner-scoped database access
firestore.indexes.json     Due-schedule query index
```

## Requirements

- Flutter SDK compatible with Dart `^3.8.1`
- Android SDK and NDK `28.2.13676358`
- Node.js 20 for Firebase Functions
- A configured Firebase project with Authentication, Firestore, Messaging,
  Cloud Functions, and Cloud Scheduler

The repository is currently configured for Firebase project
`medicine-schedule-c5f69`.

## Setup

```powershell
flutter pub get
cd functions
npm install
cd ..
flutter run
```

Ensure these generated Firebase configuration files are available:

- `android/app/google-services.json`
- `ios/Runner/GoogleService-Info.plist`
- `lib/firebase_options.dart`

## Android permissions

The app requests notification, exact-alarm, full-screen-intent, microphone,
wake-lock, reboot, and media-playback foreground-service access. On recent
Android versions, users may need to enable exact alarms and full-screen alarms
from system settings.

Android does not deliver alarms after the user explicitly force-stops the app.
Opening the app again restores normal scheduling.

## Testing

```powershell
flutter analyze
flutter test

cd android
.\gradlew.bat :app:testDebugUnitTest :app:processDebugMainManifest
cd ..

cd functions
npm run lint
npm test
```

Build APKs with:

```powershell
flutter build apk --debug
flutter build apk --release
```

Physical-device testing is required for lock-screen display, Doze behavior,
exact-alarm permission, full-screen intent permission, reboot restoration,
recording, snooze, and custom audio playback.

## Firebase deployment

```powershell
npx -y firebase-tools@latest deploy --only "functions,firestore" `
  --project "medicine-schedule-c5f69"
```

The deploying account needs permission to act as the project's App Engine
service account.
