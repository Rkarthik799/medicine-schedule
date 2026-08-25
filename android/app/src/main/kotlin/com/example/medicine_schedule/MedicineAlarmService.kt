package com.example.medicine_schedule

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.MediaPlayer
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import java.io.File

class MedicineAlarmService : Service() {
    private var player: MediaPlayer? = null
    private var wakeLock: PowerManager.WakeLock? = null
    private val handler = Handler(Looper.getMainLooper())
    private val stopRunnable = Runnable { stopAlarm() }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == AlarmContract.ACTION_STOP_SERVICE) {
            stopAlarm()
            return START_NOT_STICKY
        }
        val payload = intent?.getStringExtra(AlarmContract.EXTRA_PAYLOAD)
            ?.let { runCatching { AlarmPayload.fromJson(it) }.getOrNull() }
            ?: run {
                stopSelf()
                return START_NOT_STICKY
            }

        createNotificationChannel()
        val notification = buildNotification(payload)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                AlarmContract.NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK
            )
        } else {
            startForeground(AlarmContract.NOTIFICATION_ID, notification)
        }
        acquireWakeLock()
        startAudio(payload)

        val duration = settings().getInt(
            AlarmContract.KEY_MAX_RING_SECONDS,
            AlarmContract.DEFAULT_MAX_RING_SECONDS
        ).coerceIn(1, AlarmContract.DEFAULT_MAX_RING_SECONDS)
        handler.removeCallbacks(stopRunnable)
        handler.postDelayed(stopRunnable, duration * 1_000L)
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        releaseResources()
        super.onDestroy()
    }

    private fun buildNotification(payload: AlarmPayload): Notification {
        val fullScreen = PendingIntent.getActivity(
            this,
            AlarmScheduler.requestCode(payload.id, "fullscreen"),
            AlarmActivity.intent(this, payload),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val dismiss = actionIntent(payload, AlarmContract.ACTION_DISMISS, "dismiss")
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, AlarmContract.NOTIFICATION_CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        builder
            .setSmallIcon(android.R.drawable.ic_lock_idle_alarm)
            .setContentTitle(payload.medicine)
            .setContentText(payload.dosage.ifBlank { getString(R.string.alarm_notification_text) })
            .setCategory(Notification.CATEGORY_ALARM)
            .setPriority(Notification.PRIORITY_MAX)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setOngoing(true)
            .setAutoCancel(false)
            .setFullScreenIntent(fullScreen, true)
            .setContentIntent(fullScreen)
            .addAction(Notification.Action.Builder(0, getString(R.string.dismiss), dismiss).build())
        if (settings().getBoolean(AlarmContract.KEY_SNOOZE_ENABLED, false)) {
            val snooze = actionIntent(payload, AlarmContract.ACTION_SNOOZE, "snooze")
            builder.addAction(
                Notification.Action.Builder(0, getString(R.string.snooze), snooze).build()
            )
        }
        return builder.build()
    }

    private fun actionIntent(
        payload: AlarmPayload,
        action: String,
        kind: String
    ): PendingIntent {
        val intent = Intent(action, Uri.parse("medicine-alarm://action/$kind/${Uri.encode(payload.id)}"), this, ActionReceiver::class.java)
            .putExtra(AlarmContract.EXTRA_PAYLOAD, payload.toJson())
        return PendingIntent.getBroadcast(
            this,
            AlarmScheduler.requestCode(payload.id, kind),
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(NotificationManager::class.java)
        val channel = NotificationChannel(
            AlarmContract.NOTIFICATION_CHANNEL_ID,
            getString(R.string.alarm_channel_name),
            NotificationManager.IMPORTANCE_HIGH
        ).apply {
            description = getString(R.string.alarm_channel_description)
            lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            setSound(null, null)
            enableVibration(true)
        }
        manager.createNotificationChannel(channel)
    }

    private fun acquireWakeLock() {
        if (wakeLock?.isHeld == true) return
        wakeLock = getSystemService(PowerManager::class.java)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "$packageName:medicineAlarm")
            .apply {
                setReferenceCounted(false)
                acquire(35_000L)
            }
    }

    private fun startAudio(payload: AlarmPayload) {
        player?.release()
        player = createCustomPlayer(payload.audioPath) ?: MediaPlayer.create(
            this,
            R.raw.medicine_alert,
            alarmAudioAttributes(),
            AudioManager.AUDIO_SESSION_ID_GENERATE
        )
        player?.apply {
            isLooping = true
            setOnErrorListener { mediaPlayer, _, _ ->
                mediaPlayer.release()
                player = null
                true
            }
            start()
        }
    }

    private fun createCustomPlayer(medicineAudioPath: String?): MediaPlayer? {
        val rawPath = medicineAudioPath?.takeIf(String::isNotBlank)
            ?: settings().getString(AlarmContract.KEY_AUDIO_PATH, null)
                ?.takeIf(String::isNotBlank)
            ?: return null
        val file = File(rawPath)
        val allowedRoots = listOfNotNull(
            filesDir,
            noBackupFilesDir,
            cacheDir,
            File(applicationInfo.dataDir)
        ).map {
            it.canonicalFile.toPath()
        }
        val path = runCatching { file.canonicalFile.toPath() }.getOrNull() ?: return null
        if (!allowedRoots.any(path::startsWith) || !file.isFile || !file.canRead()) return null
        return runCatching {
            MediaPlayer().apply {
                setAudioAttributes(alarmAudioAttributes())
                setDataSource(file.absolutePath)
                prepare()
            }
        }.getOrNull()
    }

    private fun alarmAudioAttributes(): AudioAttributes =
        AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_ALARM)
            .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
            .build()

    private fun stopAlarm() {
        releaseResources()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }
        stopSelf()
    }

    private fun releaseResources() {
        handler.removeCallbacks(stopRunnable)
        player?.runCatching { stop() }
        player?.release()
        player = null
        wakeLock?.takeIf(PowerManager.WakeLock::isHeld)?.release()
        wakeLock = null
    }

    private fun settings() = getSharedPreferences(AlarmContract.PREFS_SETTINGS, Context.MODE_PRIVATE)

    companion object {
        fun startIntent(context: Context, payload: AlarmPayload) =
            Intent(context, MedicineAlarmService::class.java)
                .putExtra(AlarmContract.EXTRA_PAYLOAD, payload.toJson())

        fun stop(context: Context) {
            context.stopService(Intent(context, MedicineAlarmService::class.java))
        }
    }
}
