package com.example.medicine_schedule

import android.content.Context

class AlarmRegistry(context: Context) {
    private val preferences = context.applicationContext.getSharedPreferences(
        AlarmContract.PREFS_REGISTRY,
        Context.MODE_PRIVATE
    )

    @Synchronized
    fun put(payload: AlarmPayload) {
        check(preferences.edit().putString(payload.id, payload.toJson()).commit()) {
            "Unable to persist alarm ${payload.id}"
        }
    }

    fun get(id: String): AlarmPayload? =
        preferences.getString(id, null)?.let { runCatching { AlarmPayload.fromJson(it) }.getOrNull() }

    fun all(): List<AlarmPayload> = preferences.all.values.mapNotNull {
        (it as? String)?.let { value -> runCatching { AlarmPayload.fromJson(value) }.getOrNull() }
    }

    @Synchronized
    fun remove(id: String) {
        preferences.edit().remove(id).commit()
    }

    @Synchronized
    fun clear() {
        preferences.edit().clear().commit()
    }
}
