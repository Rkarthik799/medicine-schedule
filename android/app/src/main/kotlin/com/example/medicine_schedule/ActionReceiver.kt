package com.example.medicine_schedule

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

class ActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val payload = intent.getStringExtra(AlarmContract.EXTRA_PAYLOAD)
            ?.let { runCatching { AlarmPayload.fromJson(it) }.getOrNull() }
        MedicineAlarmService.stop(context)
        AlarmActivity.finishActive()

        if (intent.action == AlarmContract.ACTION_SNOOZE && payload != null) {
            val preferences = context.getSharedPreferences(
                AlarmContract.PREFS_SETTINGS,
                Context.MODE_PRIVATE
            )
            if (!preferences.getBoolean(AlarmContract.KEY_SNOOZE_ENABLED, false)) {
                return
            }
            val minutes = preferences.getInt(
                AlarmContract.KEY_SNOOZE_MINUTES,
                AlarmContract.DEFAULT_SNOOZE_MINUTES
            )
            AlarmScheduler(context).scheduleSnooze(payload, minutes)
        }
    }
}
