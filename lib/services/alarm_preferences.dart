import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum AlarmMode {
  notification,
  alarm;

  static AlarmMode fromStorage(String? value) {
    return AlarmMode.values.firstWhere(
      (mode) => mode.name == value,
      orElse: () => AlarmMode.notification,
    );
  }
}

class AlarmPreferences extends ChangeNotifier {
  AlarmPreferences._();
  factory AlarmPreferences() => instance;

  static final AlarmPreferences instance = AlarmPreferences._();

  static const String _alarmModeKey = 'global_alarm_mode';
  static const String _snoozeEnabledKey = 'global_snooze_enabled';
  static const String _snoozeMinutesKey = 'global_snooze_minutes';
  static const String _customAudioPathKey = 'global_custom_audio_path';

  SharedPreferences? _preferences;
  Future<void>? _initialization;

  AlarmMode _alarmMode = AlarmMode.notification;
  bool _snoozeEnabled = false;
  int _snoozeMinutes = 5;
  String? _customAudioPath;

  AlarmMode get alarmMode => _alarmMode;
  bool get snoozeEnabled => _snoozeEnabled;
  int get snoozeMinutes => _snoozeMinutes;
  String? get customAudioPath => _customAudioPath;
  bool get isInitialized => _preferences != null;

  Future<void> initialize() async {
    if (isInitialized) return;
    final initialization = _initialization ??= _load();
    try {
      await initialization;
    } catch (_) {
      if (identical(_initialization, initialization)) {
        _initialization = null;
      }
      rethrow;
    }
  }

  Future<void> _load() async {
    final preferences = await SharedPreferences.getInstance();
    _preferences = preferences;
    _alarmMode = AlarmMode.fromStorage(preferences.getString(_alarmModeKey));
    _snoozeEnabled = preferences.getBool(_snoozeEnabledKey) ?? false;
    _snoozeMinutes = _validSnoozeMinutes(
      preferences.getInt(_snoozeMinutesKey) ?? 5,
    );
    final storedPath = preferences.getString(_customAudioPathKey);
    _customAudioPath = storedPath == null || storedPath.trim().isEmpty
        ? null
        : storedPath;
    notifyListeners();
  }

  Future<void> setAlarmMode(AlarmMode value) async {
    await initialize();
    if (_alarmMode == value) return;
    await _preferences!.setString(_alarmModeKey, value.name);
    _alarmMode = value;
    notifyListeners();
  }

  Future<void> setSnoozeEnabled(bool value) async {
    await initialize();
    if (_snoozeEnabled == value) return;
    await _preferences!.setBool(_snoozeEnabledKey, value);
    _snoozeEnabled = value;
    notifyListeners();
  }

  Future<void> setSnoozeMinutes(int value) async {
    final validValue = _validSnoozeMinutes(value);
    await initialize();
    if (_snoozeMinutes == validValue) return;
    await _preferences!.setInt(_snoozeMinutesKey, validValue);
    _snoozeMinutes = validValue;
    notifyListeners();
  }

  Future<void> setCustomAudioPath(String? value) async {
    await initialize();
    final normalizedValue = value == null || value.trim().isEmpty
        ? null
        : value;
    if (_customAudioPath == normalizedValue) return;
    if (normalizedValue == null) {
      await _preferences!.remove(_customAudioPathKey);
    } else {
      await _preferences!.setString(_customAudioPathKey, normalizedValue);
    }
    _customAudioPath = normalizedValue;
    notifyListeners();
  }

  static int _validSnoozeMinutes(int value) {
    return math.max(1, math.min(30, value));
  }
}
