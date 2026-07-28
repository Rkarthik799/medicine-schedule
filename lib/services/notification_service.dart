import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:timezone/timezone.dart' as tz;
import 'package:android_alarm_manager_plus/android_alarm_manager_plus.dart';

@pragma('vm:entry-point')
Future<void> _alarmCallback(int id, Map<String, dynamic> params) async {
  print("🔥🔥🔥 ALARM CALLBACK EXECUTED 🔥🔥🔥");
  WidgetsFlutterBinding.ensureInitialized();
  final notificationService = NotificationService();
  await notificationService.initNotification();
  final notificationId = params['id'] as int;

  // Check whether FCM already delivered this notification
  final alreadyDelivered = await notificationService
      .wasNotificationDeliveredByFCM(notificationId);

  if (alreadyDelivered) {
    print("✅ FCM already delivered. Skipping local notification.");
    return;
  }

  await notificationService._showInstantNotification(
    id: notificationId,
    title: params['title'] as String? ?? '',
    body: params['body'] as String? ?? '',
  );
}

class NotificationService {
  static final NotificationService _notificationService =
      NotificationService._internal();

  factory NotificationService() => _notificationService;

  NotificationService._internal();

  final FlutterLocalNotificationsPlugin flutterLocalNotificationsPlugin =
      FlutterLocalNotificationsPlugin();

  /// Initialize notifications
  Future<void> initNotification() async {
    print('🟢 [NotificationService] Initializing notifications...');

    const AndroidInitializationSettings initializationSettingsAndroid =
        AndroidInitializationSettings('@mipmap/ic_launcher');

    const InitializationSettings initializationSettings =
        InitializationSettings(android: initializationSettingsAndroid);

    await flutterLocalNotificationsPlugin.initialize(initializationSettings);
    await _configureLocalTimeZone();

    // ✅ Create custom notification channel
    const AndroidNotificationChannel channel = AndroidNotificationChannel(
      'medicine_channel_v2', // must match your notification channel ID
      'Medicine Notifications',
      description: 'Reminders for taking medicines on time',
      importance: Importance.max,
      playSound: true,
      sound: RawResourceAndroidNotificationSound('medicine_alert'),
    );

    final androidPlugin = flutterLocalNotificationsPlugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();

    await androidPlugin?.createNotificationChannel(channel);
    print('📢 [NotificationService] Custom notification channel created.');

    print('✅ [NotificationService] Initialization complete.');
  }

  /// Configure timezone
  Future<void> _configureLocalTimeZone() async {
    tz.initializeTimeZones();

    try {
      final timezoneInfo = await FlutterTimezone.getLocalTimezone();

      print("🌍 Timezone: ${timezoneInfo.identifier}");

      tz.setLocalLocation(tz.getLocation(timezoneInfo.identifier));
    } catch (e) {
      print("⚠️ Timezone Error: $e");

      tz.setLocalLocation(tz.getLocation("Asia/Kolkata"));
    }
  }

  /// 🔔 Schedule Notification Using Alarm Manager (works offline / app killed)
  Future<void> scheduleExactAlarm({
    required int id,
    required String title,
    required String body,
    required DateTime scheduledDate,
  }) async {
    final duration = scheduledDate.difference(DateTime.now());

    print('🕒 [NotificationService] Scheduling alarm...');
    print('🕒 [NotificationService] → ID: $id');
    print('🕒 [NotificationService] → Title: $title');
    print('🕒 [NotificationService] → Body: $body');
    print('🕒 [NotificationService] → Scheduled for: $scheduledDate');
    print('🕒 [NotificationService] → Duration until trigger: $duration');

    if (duration.isNegative) {
      print(
        "⚠️ [NotificationService] Scheduled time already passed. Skipping notification.",
      );
      return;
    }

    await AndroidAlarmManager.oneShot(
      duration,
      id, // unique id
      _alarmCallback, // callback when alarm fires
      exact: true,
      wakeup: true,
      rescheduleOnReboot: true,
      params: {"id": id, "title": title, "body": body},
    );

    print("✅ [NotificationService] Alarm successfully scheduled.");
  }

  /// Show instant notification (includes debug + fallback)
  Future<void> _showInstantNotification({
    required int id,
    required String title,
    required String body,
  }) async {
    const String soundName =
        'medicine_alert'; // file in res/raw (without extension)
    const String channelId =
        'medicine_channel_v2'; // change forces new sound config

    print('🔔 [NotificationService] → Showing notification');
    print('🔔 [NotificationService] → ID: $id, Title: $title');
    print('🔔 [NotificationService] → Attempting custom sound: $soundName');

    final androidDetails = AndroidNotificationDetails(
      channelId,
      'Medicine Notifications',
      channelDescription: 'Reminders for taking medicines on time',
      importance: Importance.max,
      priority: Priority.high,
      playSound: true,
      sound: RawResourceAndroidNotificationSound(soundName),
      enableVibration: true,
      ticker: 'Medicine Reminder',
    );

    final platformDetails = NotificationDetails(android: androidDetails);

    try {
      await flutterLocalNotificationsPlugin.show(
        id,
        title,
        body,
        platformDetails,
      );
      print(
        '✅ [NotificationService] Notification shown with CUSTOM sound ($soundName).',
      );
    } catch (e) {
      print('❌ [NotificationService] Error showing notification: $e');
      print('⚠️ [NotificationService] Falling back to default sound...');

      final fallbackAndroid = AndroidNotificationDetails(
        channelId,
        'Medicine Notifications',
        channelDescription: 'Reminders for taking medicines on time',
        importance: Importance.max,
        priority: Priority.high,
        playSound: false, // no sound fallback
      );

      final fallback = NotificationDetails(android: fallbackAndroid);

      try {
        await flutterLocalNotificationsPlugin.show(id, title, body, fallback);
        print(
          '✅ [NotificationService] Fallback notification shown (no sound).',
        );
      } catch (e2) {
        print('❌ [NotificationService] Fallback failed too: $e2');
      }
    }
  }

  /// Cancel a specific notification
  Future<void> cancelNotification(int id) async {
    print('🗑️ [NotificationService] Cancelling notification ID: $id');
    await flutterLocalNotificationsPlugin.cancel(id);
  }

  /// Cancel scheduled Android alarm (android_alarm_manager_plus)
  Future<void> cancelScheduledAlarm(int id) async {
    try {
      print('🗑️ [NotificationService] Cancelling scheduled alarm ID: $id');
      await AndroidAlarmManager.cancel(id);
    } catch (e) {
      print('⚠️ [NotificationService] Error cancelling alarm $id: $e');
    }
  }

  /// Cancel all notifications
  Future<void> cancelAllNotifications() async {
    print('🧹 [NotificationService] Cancelling ALL notifications');
    await flutterLocalNotificationsPlugin.cancelAll();
  }

  Future<void> markAsDeliveredByFCM(int id) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool("fcm_$id", true);
  }

  Future<bool> wasNotificationDeliveredByFCM(int id) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool("fcm_$id") ?? false;
  }

  Future<void> clearDeliveredFlag(int id) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove("fcm_$id");
  }
}
