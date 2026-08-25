import 'package:flutter_test/flutter_test.dart';
import 'package:medicine_schedule/services/alarm_preferences.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'loads and persists global alarm settings with safe snooze limits',
    () async {
      SharedPreferences.setMockInitialValues({
        'global_alarm_mode': 'alarm',
        'global_snooze_enabled': true,
        'global_snooze_minutes': 10,
        'global_custom_audio_path': '/private/alarm.m4a',
      });

      final preferences = AlarmPreferences.instance;
      await preferences.initialize();

      expect(preferences.alarmMode, AlarmMode.alarm);
      expect(preferences.snoozeEnabled, isTrue);
      expect(preferences.snoozeMinutes, 10);
      expect(preferences.customAudioPath, '/private/alarm.m4a');

      await preferences.setSnoozeMinutes(90);
      expect(preferences.snoozeMinutes, 30);

      await preferences.setCustomAudioPath(null);
      expect(preferences.customAudioPath, isNull);
    },
  );
}
