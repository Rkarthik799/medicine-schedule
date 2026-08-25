package com.example.medicine_schedule

object AlarmContract {
    const val CHANNEL = "com.example.medicine_schedule/alarm"
    const val NOTIFICATION_CHANNEL_ID = "medicine_alarm_fullscreen"
    const val NOTIFICATION_ID = 41001

    const val ACTION_TRIGGER = "com.example.medicine_schedule.action.TRIGGER"
    const val ACTION_SNOOZE_TRIGGER = "com.example.medicine_schedule.action.SNOOZE_TRIGGER"
    const val ACTION_DISMISS = "com.example.medicine_schedule.action.DISMISS"
    const val ACTION_SNOOZE = "com.example.medicine_schedule.action.SNOOZE"
    const val ACTION_STOP_SERVICE = "com.example.medicine_schedule.action.STOP_SERVICE"

    const val EXTRA_PAYLOAD = "alarm_payload"
    const val EXTRA_SNOOZE_MINUTES = "snooze_minutes"
    const val EXTRA_TRIGGER_AT = "trigger_at"

    const val PREFS_REGISTRY = "native_medicine_alarm_registry"
    const val PREFS_SETTINGS = "native_medicine_alarm_settings"
    const val KEY_SNOOZE_ENABLED = "snooze_enabled"
    const val KEY_SNOOZE_MINUTES = "snooze_minutes"
    const val KEY_MAX_RING_SECONDS = "max_ring_seconds"
    const val KEY_AUDIO_PATH = "audio_path"

    const val DEFAULT_SNOOZE_MINUTES = 10
    const val DEFAULT_MAX_RING_SECONDS = 30
}
