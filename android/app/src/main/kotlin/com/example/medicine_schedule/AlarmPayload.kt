package com.example.medicine_schedule

import org.json.JSONArray
import org.json.JSONObject
import java.time.ZoneId

data class AlarmPayload(
    val id: String,
    val medicine: String,
    val dosage: String,
    val localTime: String,
    val zoneId: String,
    val recurrence: Recurrence,
    val daysOfWeek: Set<Int>,
    val audioPath: String? = null,
    val enabled: Boolean = true
) {
    enum class Recurrence { ONCE, DAILY, WEEKLY }

    fun toJson(): String = JSONObject()
        .put("id", id)
        .put("medicine", medicine)
        .put("dosage", dosage)
        .put("localTime", localTime)
        .put("zoneId", zoneId)
        .put("recurrence", recurrence.name)
        .put("daysOfWeek", JSONArray(daysOfWeek.sorted()))
        .put("audioPath", audioPath ?: JSONObject.NULL)
        .put("enabled", enabled)
        .toString()

    companion object {
        fun fromJson(value: String): AlarmPayload {
            val json = JSONObject(value)
            val days = json.optJSONArray("daysOfWeek")
            return AlarmPayload(
                id = json.getString("id"),
                medicine = json.optString("medicine", "Medicine"),
                dosage = json.optString("dosage"),
                localTime = json.getString("localTime"),
                zoneId = validZone(json.optString("zoneId")),
                recurrence = runCatching {
                    Recurrence.valueOf(json.optString("recurrence", "ONCE").uppercase())
                }.getOrDefault(Recurrence.ONCE),
                daysOfWeek = buildSet {
                    if (days != null) for (index in 0 until days.length()) {
                        days.optInt(index).takeIf { it in 1..7 }?.let(::add)
                    }
                },
                audioPath = json.optString("audioPath")
                    .takeIf { it.isNotBlank() && it != "null" },
                enabled = json.optBoolean("enabled", true)
            )
        }

        @Suppress("UNCHECKED_CAST")
        fun fromMap(map: Map<*, *>): AlarmPayload {
            fun text(vararg keys: String): String? =
                keys.firstNotNullOfOrNull { map[it]?.toString()?.takeIf(String::isNotBlank) }

            val id = text("id", "alarmId")
                ?: throw IllegalArgumentException("Alarm id is required")
            val time = text("localTime", "time")
                ?: throw IllegalArgumentException("localTime (HH:mm) is required")
            val recurrence = runCatching {
                Recurrence.valueOf((text("recurrence", "repeat") ?: "once").uppercase())
            }.getOrElse { throw IllegalArgumentException("recurrence must be once, daily, or weekly") }
            val rawDays = map["daysOfWeek"] as? List<*> ?: emptyList<Any>()
            return AlarmPayload(
                id = id,
                medicine = text("medicine", "medicineName", "title") ?: "Medicine",
                dosage = text("dosage", "dose") ?: "",
                localTime = time,
                zoneId = validZone(text("zoneId", "timezone")),
                recurrence = recurrence,
                daysOfWeek = rawDays.mapNotNull {
                    (it as? Number)?.toInt()?.takeIf { day -> day in 1..7 }
                }.toSet(),
                audioPath = text("audioPath", "audio")
            ).also {
                AlarmTimeCalculator.parseLocalTime(it.localTime)
                require(it.recurrence != Recurrence.WEEKLY || it.daysOfWeek.isNotEmpty()) {
                    "Weekly alarms require daysOfWeek using ISO values 1 (Monday) through 7 (Sunday)"
                }
            }
        }

        private fun validZone(candidate: String?): String {
            val fallback = ZoneId.systemDefault().id
            if (candidate.isNullOrBlank()) return fallback
            return runCatching { ZoneId.of(candidate).id }.getOrDefault(fallback)
        }
    }
}
