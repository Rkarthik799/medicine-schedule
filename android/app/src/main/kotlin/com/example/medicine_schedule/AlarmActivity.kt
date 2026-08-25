package com.example.medicine_schedule

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.view.View
import android.view.WindowManager
import android.widget.Button
import android.widget.TextView
import java.lang.ref.WeakReference
import java.time.LocalTime
import java.time.format.DateTimeFormatter

class AlarmActivity : Activity() {
    private var payload: AlarmPayload? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        activeActivity = WeakReference(this)
        configureLockScreen()
        setContentView(R.layout.activity_alarm)

        val alarm = parsePayload(intent)
        if (alarm == null) {
            finish()
            return
        }
        bindAlarm(alarm)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        parsePayload(intent)?.let(::bindAlarm)
    }

    private fun parsePayload(intent: Intent): AlarmPayload? =
        intent.getStringExtra(AlarmContract.EXTRA_PAYLOAD)
            ?.let { runCatching { AlarmPayload.fromJson(it) }.getOrNull() }

    private fun bindAlarm(alarm: AlarmPayload) {
        payload = alarm
        findViewById<TextView>(R.id.medicine_name).text = alarm.medicine
        findViewById<TextView>(R.id.dosage).text =
            alarm.dosage.ifBlank { getString(R.string.dosage_not_provided) }
        findViewById<TextView>(R.id.alarm_time).text = displayTime(alarm.localTime)

        val preferences = getSharedPreferences(AlarmContract.PREFS_SETTINGS, MODE_PRIVATE)
        val snoozeMinutes = preferences.getInt(
            AlarmContract.KEY_SNOOZE_MINUTES,
            AlarmContract.DEFAULT_SNOOZE_MINUTES
        )
        val snoozeEnabled = preferences.getBoolean(
            AlarmContract.KEY_SNOOZE_ENABLED,
            false
        )
        findViewById<Button>(R.id.dismiss_button).setOnClickListener { dismiss() }
        findViewById<Button>(R.id.snooze_button).apply {
            visibility = if (snoozeEnabled) View.VISIBLE else View.GONE
            text = getString(R.string.snooze_minutes, snoozeMinutes)
            setOnClickListener { snooze(snoozeMinutes) }
        }
    }

    override fun onDestroy() {
        if (activeActivity?.get() === this) activeActivity = null
        super.onDestroy()
    }

    private fun configureLockScreen() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(true)
            setTurnScreenOn(true)
            (getSystemService(Context.KEYGUARD_SERVICE) as android.app.KeyguardManager)
                .requestDismissKeyguard(this, null)
        } else {
            @Suppress("DEPRECATION")
            window.addFlags(
                WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                    WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON or
                    WindowManager.LayoutParams.FLAG_DISMISS_KEYGUARD
            )
        }
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
    }

    private fun dismiss() {
        MedicineAlarmService.stop(this)
        finishAndRemoveTask()
    }

    private fun snooze(minutes: Int) {
        payload?.let { AlarmScheduler(this).scheduleSnooze(it, minutes) }
        MedicineAlarmService.stop(this)
        finishAndRemoveTask()
    }

    private fun displayTime(value: String): String = runCatching {
        LocalTime.parse(value, DateTimeFormatter.ofPattern("H:mm"))
            .format(DateTimeFormatter.ofPattern("h:mm a"))
    }.getOrDefault(value)

    companion object {
        private var activeActivity: WeakReference<AlarmActivity>? = null

        fun intent(context: Context, payload: AlarmPayload) =
            Intent(context, AlarmActivity::class.java)
                .putExtra(AlarmContract.EXTRA_PAYLOAD, payload.toJson())
                .addFlags(
                    Intent.FLAG_ACTIVITY_NEW_TASK or
                        Intent.FLAG_ACTIVITY_CLEAR_TOP or
                        Intent.FLAG_ACTIVITY_SINGLE_TOP
                )

        fun finishActive() {
            activeActivity?.get()?.let { activity ->
                activity.runOnUiThread { activity.finish() }
            }
        }
    }
}
