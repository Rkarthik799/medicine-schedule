package com.example.medicine_schedule

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import androidx.core.content.ContextCompat

class TriggerReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val payload = intent.getStringExtra(AlarmContract.EXTRA_PAYLOAD)
            ?.let { runCatching { AlarmPayload.fromJson(it) }.getOrNull() }
            ?: return

        if (intent.action == AlarmContract.ACTION_TRIGGER) {
            AlarmScheduler(context).scheduleNext(payload, System.currentTimeMillis())
        }

        ContextCompat.startForegroundService(
            context,
            MedicineAlarmService.startIntent(context, payload)
        )
    }
}
