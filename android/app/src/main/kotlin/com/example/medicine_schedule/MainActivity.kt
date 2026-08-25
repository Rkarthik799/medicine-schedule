package com.example.medicine_schedule

import android.app.AlarmManager
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.android.FlutterActivity
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            AlarmContract.CHANNEL
        ).setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "schedule" -> {
                        val arguments = call.arguments as? Map<*, *>
                            ?: throw IllegalArgumentException("schedule requires an argument map")
                        val payloadMap = arguments["alarm"] as? Map<*, *> ?: arguments
                        val scheduled = AlarmScheduler(this).schedule(AlarmPayload.fromMap(payloadMap))
                        result.success(
                            mapOf(
                                "triggerAtMillis" to scheduled.triggerAtMillis,
                                "exact" to scheduled.exact
                            )
                        )
                    }
                    "cancel" -> {
                        val id = call.argument<Any>("id")?.toString()
                            ?: throw IllegalArgumentException("cancel requires id")
                        AlarmScheduler(this).cancel(id)
                        result.success(null)
                    }
                    "cancelAll" -> {
                        AlarmScheduler(this).cancelAll()
                        result.success(null)
                    }
                    "updateSettings" -> {
                        val arguments = call.arguments as? Map<*, *> ?: emptyMap<Any, Any>()
                        updateSettings(arguments)
                        result.success(null)
                    }
                    "stopActiveAlarm" -> {
                        MedicineAlarmService.stop(this)
                        AlarmActivity.finishActive()
                        result.success(null)
                    }
                    "checkPermissions", "getPermissionStatus" ->
                        result.success(permissionStatus())
                    "openPermissionSettings", "openSettings" -> {
                        val type = call.argument<String>("type") ?: "app"
                        openPermissionSettings(type)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            } catch (error: Exception) {
                result.error("NATIVE_ALARM_ERROR", error.message, null)
            }
        }
    }

    private fun updateSettings(arguments: Map<*, *>) {
        val editor = getSharedPreferences(
            AlarmContract.PREFS_SETTINGS,
            Context.MODE_PRIVATE
        ).edit()
        (arguments["snoozeEnabled"] as? Boolean)?.let {
            editor.putBoolean(AlarmContract.KEY_SNOOZE_ENABLED, it)
        }
        (arguments["snoozeMinutes"] as? Number)?.toInt()?.let {
            editor.putInt(AlarmContract.KEY_SNOOZE_MINUTES, it.coerceIn(1, 120))
        }
        (arguments["maxRingSeconds"] as? Number)?.toInt()?.let {
            editor.putInt(
                AlarmContract.KEY_MAX_RING_SECONDS,
                it.coerceIn(1, AlarmContract.DEFAULT_MAX_RING_SECONDS)
            )
        }
        if (arguments.containsKey("audioPath")) {
            val path = arguments["audioPath"]?.toString()?.takeIf(String::isNotBlank)
            editor.putString(AlarmContract.KEY_AUDIO_PATH, path)
        }
        check(editor.commit()) { "Unable to persist alarm settings" }
    }

    private fun permissionStatus(): Map<String, Boolean> {
        val alarms = getSystemService(AlarmManager::class.java)
        val notifications = getSystemService(NotificationManager::class.java)
        val exact = Build.VERSION.SDK_INT < Build.VERSION_CODES.S ||
            alarms.canScheduleExactAlarms()
        val fullScreen = Build.VERSION.SDK_INT < Build.VERSION_CODES.UPSIDE_DOWN_CAKE ||
            notifications.canUseFullScreenIntent()
        val notification = Build.VERSION.SDK_INT < Build.VERSION_CODES.N ||
            notifications.areNotificationsEnabled()
        return mapOf(
            "exactAlarm" to exact,
            "fullScreenIntent" to fullScreen,
            "notifications" to notification
        )
    }

    private fun openPermissionSettings(type: String) {
        val intent = when (type.lowercase()) {
            "exactalarm", "exact_alarm" -> if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM, Uri.parse("package:$packageName"))
            } else null
            "fullscreen", "full_screen_intent" ->
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                    Intent(Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT, Uri.parse("package:$packageName"))
                } else null
            "notifications" -> if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                    .putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
            } else null
            else -> null
        } ?: Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName"))
        startActivity(intent)
    }
}
