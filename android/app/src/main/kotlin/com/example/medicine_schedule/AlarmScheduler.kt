package com.example.medicine_schedule

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import java.time.Instant

class AlarmScheduler(private val context: Context) {
    private val alarmManager = context.getSystemService(AlarmManager::class.java)
    private val registry = AlarmRegistry(context)

    data class ScheduleResult(val triggerAtMillis: Long, val exact: Boolean)

    fun schedule(payload: AlarmPayload, persist: Boolean = true): ScheduleResult {
        val trigger = AlarmTimeCalculator.nextTrigger(payload)
            ?: throw IllegalArgumentException("Alarm has no future occurrence")
        if (persist) registry.put(payload)
        return scheduleAt(payload, trigger, snooze = false)
    }

    fun scheduleNext(payload: AlarmPayload, afterMillis: Long = System.currentTimeMillis()) {
        if (payload.recurrence == AlarmPayload.Recurrence.ONCE) {
            registry.remove(payload.id)
            return
        }
        AlarmTimeCalculator.nextTrigger(payload, Instant.ofEpochMilli(afterMillis))
            ?.let { scheduleAt(payload, it, snooze = false) }
    }

    fun scheduleSnooze(payload: AlarmPayload, minutes: Int): ScheduleResult {
        val safeMinutes = minutes.coerceIn(1, 120)
        return scheduleAt(
            payload,
            Instant.ofEpochMilli(System.currentTimeMillis() + safeMinutes * 60_000L),
            snooze = true
        )
    }

    fun cancel(id: String) {
        alarmManager.cancel(triggerIntent(id, snooze = false, payload = null))
        alarmManager.cancel(triggerIntent(id, snooze = true, payload = null))
        registry.remove(id)
    }

    fun cancelAll() {
        registry.all().forEach {
            alarmManager.cancel(triggerIntent(it.id, snooze = false, payload = null))
            alarmManager.cancel(triggerIntent(it.id, snooze = true, payload = null))
        }
        registry.clear()
    }

    fun restoreAll() {
        registry.all().filter(AlarmPayload::enabled).forEach { payload ->
            runCatching { schedule(payload, persist = false) }
        }
    }

    private fun scheduleAt(payload: AlarmPayload, trigger: Instant, snooze: Boolean): ScheduleResult {
        val operation = triggerIntent(payload.id, snooze, payload)
        val showIntent = PendingIntent.getActivity(
            context,
            requestCode(payload.id, "show"),
            AlarmActivity.intent(context, payload),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val exactAllowed = Build.VERSION.SDK_INT < Build.VERSION_CODES.S ||
            alarmManager.canScheduleExactAlarms()
        if (exactAllowed) {
            try {
                alarmManager.setAlarmClock(
                    AlarmManager.AlarmClockInfo(trigger.toEpochMilli(), showIntent),
                    operation
                )
                return ScheduleResult(trigger.toEpochMilli(), true)
            } catch (_: SecurityException) {
                // Permission can be revoked between the capability check and this call.
            }
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            alarmManager.setAndAllowWhileIdle(
                AlarmManager.RTC_WAKEUP,
                trigger.toEpochMilli(),
                operation
            )
        } else {
            alarmManager.set(AlarmManager.RTC_WAKEUP, trigger.toEpochMilli(), operation)
        }
        return ScheduleResult(trigger.toEpochMilli(), false)
    }

    private fun triggerIntent(
        id: String,
        snooze: Boolean,
        payload: AlarmPayload?
    ): PendingIntent {
        val kind = if (snooze) "snooze" else "recurrence"
        val intent = Intent(
            if (snooze) AlarmContract.ACTION_SNOOZE_TRIGGER else AlarmContract.ACTION_TRIGGER,
            Uri.parse("medicine-alarm://$kind/${Uri.encode(id)}"),
            context,
            TriggerReceiver::class.java
        )
        payload?.let {
            intent.putExtra(AlarmContract.EXTRA_PAYLOAD, it.toJson())
            intent.putExtra(AlarmContract.EXTRA_TRIGGER_AT, System.currentTimeMillis())
        }
        return PendingIntent.getBroadcast(
            context,
            requestCode(id, kind),
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }

    companion object {
        internal fun requestCode(id: String, kind: String): Int =
            "$kind:$id".hashCode() and 0x7fffffff
    }
}
