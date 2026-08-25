import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:medicine_schedule/models/medicine.dart';
import 'package:medicine_schedule/services/alarm_preferences.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

class NotificationService {
  NotificationService._();

  static final NotificationService instance = NotificationService._();
  factory NotificationService() => instance;

  static const fallbackDelay = Duration(seconds: 60);
  static const _channelId = 'medicine_channel_v3';
  static const _receiptPrefix = 'notification_receipt_';

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _initialized = false;

  Future<void> initNotification() async {
    if (_initialized) return;

    const settings = InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      iOS: DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      ),
    );
    await _plugin.initialize(
      settings,
      onDidReceiveNotificationResponse: _onNotificationResponse,
      onDidReceiveBackgroundNotificationResponse:
          notificationTapBackgroundHandler,
    );
    await _configureLocalTimeZone();

    const channel = AndroidNotificationChannel(
      _channelId,
      'Medicine Notifications',
      description: 'Reminders for taking medicines on time',
      importance: Importance.max,
    );
    await _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.createNotificationChannel(channel);
    _initialized = true;
  }

  Future<bool> requestPermissions() async {
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    final notificationsAllowed =
        await android?.requestNotificationsPermission() ?? true;
    final exactAlarmsAllowed =
        await android?.requestExactAlarmsPermission() ?? true;

    final ios = _plugin
        .resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin
        >();
    final iosAllowed =
        await ios?.requestPermissions(alert: true, badge: true, sound: true) ??
        true;
    return notificationsAllowed && exactAlarmsAllowed && iosAllowed;
  }

  Future<void> _configureLocalTimeZone() async {
    tz.initializeTimeZones();
    try {
      final timezone = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(timezone.identifier));
    } catch (_) {
      tz.setLocalLocation(tz.UTC);
    }
  }

  Future<String> currentTimeZone() async {
    await _configureLocalTimeZone();
    return tz.local.name;
  }

  Future<void> scheduleMedicine(Medicine medicine) async {
    await initNotification();
    for (final slot in medicine.notificationSlots) {
      await scheduleSlot(
        medicineId: medicine.id,
        medicineName: medicine.name,
        dosage: medicine.dosage,
        slot: slot,
        timeZone: medicine.timeZone,
      );
    }
  }

  Future<void> scheduleSlot({
    required String medicineId,
    required String medicineName,
    required String dosage,
    required MedicineNotificationSlot slot,
    String? timeZone,
  }) async {
    await initNotification();
    final location = _locationFor(timeZone);
    final firstDue = nextOccurrence(slot, location: location);
    final fallbackAt = firstDue.add(fallbackDelay);
    final payload = jsonEncode({
      'medicineId': medicineId,
      'notificationId': slot.notificationId,
    });
    await _plugin.zonedSchedule(
      slot.notificationId,
      'Time to take your medicine',
      'Medicine: $medicineName${dosage.isEmpty ? '' : ' • Dosage: $dosage'}',
      fallbackAt,
      _notificationDetails,
      androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      uiLocalNotificationDateInterpretation:
          UILocalNotificationDateInterpretation.absoluteTime,
      matchDateTimeComponents: slot.isDaily
          ? DateTimeComponents.time
          : DateTimeComponents.dayOfWeekAndTime,
      payload: payload,
    );
  }

  tz.TZDateTime nextOccurrence(
    MedicineNotificationSlot slot, {
    tz.TZDateTime? after,
    tz.Location? location,
  }) {
    final selectedLocation = location ?? after?.location ?? tz.local;
    final now = after ?? tz.TZDateTime.now(selectedLocation);
    var candidate = tz.TZDateTime(
      selectedLocation,
      now.year,
      now.month,
      now.day,
      slot.hour,
      slot.minute,
    );
    if (slot.weekDay != null) {
      final daysUntil = (slot.weekDay! - candidate.weekday + 7) % 7;
      candidate = tz.TZDateTime(
        selectedLocation,
        candidate.year,
        candidate.month,
        candidate.day + daysUntil,
        slot.hour,
        slot.minute,
      );
      if (!candidate.isAfter(now)) {
        candidate = tz.TZDateTime(
          selectedLocation,
          candidate.year,
          candidate.month,
          candidate.day + 7,
          slot.hour,
          slot.minute,
        );
      }
    } else if (!candidate.isAfter(now)) {
      candidate = tz.TZDateTime(
        selectedLocation,
        candidate.year,
        candidate.month,
        candidate.day + 1,
        slot.hour,
        slot.minute,
      );
    }
    return candidate;
  }

  Future<void> cancelMedicine(Medicine medicine) async {
    for (final slot in medicine.notificationSlots) {
      await _plugin.cancel(slot.notificationId);
    }
  }

  Future<bool> deliverRemote(Map<String, dynamic> data) async {
    await initNotification();
    final notificationId = int.tryParse('${data['notificationId'] ?? ''}');
    final occurrenceId = '${data['occurrenceId'] ?? ''}';
    if (notificationId == null || occurrenceId.isEmpty) return false;
    if (await _hasReceipt(occurrenceId)) return false;

    await _saveReceipt(occurrenceId);
    if (AlarmPreferences.instance.alarmMode == AlarmMode.alarm) {
      return true;
    }
    await _plugin.cancel(notificationId);
    await _plugin.show(
      notificationId,
      data['title'] as String? ?? 'Time to take your medicine',
      data['body'] as String? ?? 'Your medicine is due now.',
      _notificationDetails,
      payload: jsonEncode(data),
    );

    final hour = int.tryParse('${data['hour'] ?? ''}');
    final minute = int.tryParse('${data['minute'] ?? ''}');
    if (hour != null && minute != null) {
      await scheduleSlot(
        medicineId: data['medicineId'] as String? ?? '',
        medicineName: data['medicineName'] as String? ?? 'Medicine',
        dosage: data['dosage'] as String? ?? '',
        slot: MedicineNotificationSlot(
          notificationId: notificationId,
          hour: hour,
          minute: minute,
          weekDay: int.tryParse('${data['weekDay'] ?? ''}'),
        ),
        timeZone: data['timeZone'] as String?,
      );
    }
    return true;
  }

  Future<void> cancelAllNotifications() async {
    await _plugin.cancelAll();
  }

  Future<bool> _hasReceipt(String occurrenceId) async {
    final prefs = await SharedPreferences.getInstance();
    final deliveredAt = prefs.getInt('$_receiptPrefix$occurrenceId');
    if (deliveredAt == null) return false;
    return DateTime.now()
            .difference(DateTime.fromMillisecondsSinceEpoch(deliveredAt))
            .inHours <
        48;
  }

  Future<void> _saveReceipt(String occurrenceId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(
      '$_receiptPrefix$occurrenceId',
      DateTime.now().millisecondsSinceEpoch,
    );
    final staleKeys = prefs
        .getKeys()
        .where((key) => key.startsWith(_receiptPrefix))
        .where((key) {
          final value = prefs.getInt(key);
          return value == null ||
              DateTime.now()
                      .difference(DateTime.fromMillisecondsSinceEpoch(value))
                      .inHours >=
                  48;
        })
        .toList();
    for (final key in staleKeys) {
      await prefs.remove(key);
    }
  }

  tz.Location _locationFor(String? identifier) {
    if (identifier == null || identifier.isEmpty) return tz.local;
    try {
      return tz.getLocation(identifier);
    } catch (_) {
      return tz.local;
    }
  }

  static const _notificationDetails = NotificationDetails(
    android: AndroidNotificationDetails(
      _channelId,
      'Medicine Notifications',
      channelDescription: 'Reminders for taking medicines on time',
      importance: Importance.max,
      priority: Priority.high,
      category: AndroidNotificationCategory.reminder,
    ),
    iOS: DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
    ),
  );

  void _onNotificationResponse(NotificationResponse response) {
    if (kDebugMode) {
      debugPrint('Notification opened: ${response.payload}');
    }
  }
}

@pragma('vm:entry-point')
void notificationTapBackgroundHandler(NotificationResponse response) {
  if (kDebugMode) {
    debugPrint('Background notification opened: ${response.payload}');
  }
}
