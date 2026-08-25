import 'dart:io';

import 'package:flutter/services.dart';
import 'package:medicine_schedule/models/medicine.dart';
import 'package:medicine_schedule/services/alarm_preferences.dart';

class AlarmService {
  AlarmService._();

  static final AlarmService instance = AlarmService._();
  static const MethodChannel _channel = MethodChannel(
    'com.example.medicine_schedule/alarm',
  );

  bool get isSupported => Platform.isAndroid;

  Future<void> scheduleMedicine(Medicine medicine) async {
    if (!isSupported) return;
    for (final slot in medicine.notificationSlots) {
      await scheduleSlot(medicine, slot);
    }
  }

  Future<void> scheduleSlot(
    Medicine medicine,
    MedicineNotificationSlot slot,
  ) async {
    if (!isSupported) return;
    await _channel.invokeMethod<void>('schedule', {
      'id': slot.notificationId.toString(),
      'medicineId': medicine.id,
      'medicine': medicine.name,
      'dosage': medicine.dosage,
      'localTime':
          '${slot.hour.toString().padLeft(2, '0')}:'
          '${slot.minute.toString().padLeft(2, '0')}',
      'zoneId': medicine.timeZone,
      'recurrence': slot.isDaily ? 'daily' : 'weekly',
      'daysOfWeek': slot.weekDay == null ? <int>[] : [slot.weekDay],
      'audioPath': medicine.audioPath,
    });
  }

  Future<void> cancelMedicine(Medicine medicine) async {
    if (!isSupported) return;
    for (final slot in medicine.notificationSlots) {
      await cancelAlarm(slot.notificationId);
    }
  }

  Future<void> cancelAlarm(int notificationId) async {
    if (!isSupported) return;
    await _channel.invokeMethod<void>('cancel', {
      'id': notificationId.toString(),
    });
  }

  Future<void> cancelAll() async {
    if (!isSupported) return;
    await _channel.invokeMethod<void>('cancelAll');
  }

  Future<void> updateSettings(AlarmPreferences preferences) async {
    if (!isSupported) return;
    await _channel.invokeMethod<void>('updateSettings', {
      'alarmMode': preferences.alarmMode == AlarmMode.alarm,
      'snoozeEnabled': preferences.snoozeEnabled,
      'snoozeMinutes': preferences.snoozeMinutes,
      'audioPath': preferences.customAudioPath,
      'maxRingSeconds': 30,
    });
  }

  Future<bool> canScheduleExactAlarms() async {
    if (!isSupported) return true;
    final status = await _permissionStatus();
    return status['exactAlarm'] ?? false;
  }

  Future<bool> canUseFullScreenIntent() async {
    if (!isSupported) return true;
    final status = await _permissionStatus();
    return status['fullScreenIntent'] ?? false;
  }

  Future<void> requestExactAlarmPermission() async {
    if (!isSupported) return;
    await _channel.invokeMethod<void>('openPermissionSettings', {
      'type': 'exact_alarm',
    });
  }

  Future<void> requestFullScreenIntentPermission() async {
    if (!isSupported) return;
    await _channel.invokeMethod<void>('openPermissionSettings', {
      'type': 'full_screen_intent',
    });
  }

  Future<void> stopActiveAlarm() async {
    if (!isSupported) return;
    await _channel.invokeMethod<void>('stopActiveAlarm');
  }

  Future<Map<String, bool>> _permissionStatus() async {
    final raw = await _channel.invokeMapMethod<String, bool>(
      'getPermissionStatus',
    );
    return raw ?? const {};
  }
}
