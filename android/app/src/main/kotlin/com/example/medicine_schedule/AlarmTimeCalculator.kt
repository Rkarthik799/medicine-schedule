package com.example.medicine_schedule

import java.time.Clock
import java.time.Instant
import java.time.LocalTime
import java.time.ZoneId
import java.time.ZonedDateTime
import java.time.format.DateTimeFormatter
import java.time.format.DateTimeParseException

object AlarmTimeCalculator {
    private val timeFormatter = DateTimeFormatter.ofPattern("H:mm")

    fun parseLocalTime(value: String): LocalTime = try {
        LocalTime.parse(value, timeFormatter)
    } catch (error: DateTimeParseException) {
        throw IllegalArgumentException("localTime must use HH:mm", error)
    }

    fun nextTrigger(
        payload: AlarmPayload,
        after: Instant = Instant.now(Clock.systemUTC())
    ): Instant? {
        if (!payload.enabled) return null
        val zone = ZoneId.of(payload.zoneId)
        val now = after.atZone(zone)
        val time = parseLocalTime(payload.localTime)

        return when (payload.recurrence) {
            AlarmPayload.Recurrence.ONCE -> candidate(now, time, 0)
                .takeIf { it.toInstant().isAfter(after) }
                ?.toInstant()
            AlarmPayload.Recurrence.DAILY -> {
                var next = candidate(now, time, 0)
                if (!next.toInstant().isAfter(after)) next = candidate(now, time, 1)
                next.toInstant()
            }
            AlarmPayload.Recurrence.WEEKLY -> (0..7)
                .asSequence()
                .map { candidate(now, time, it.toLong()) }
                .firstOrNull {
                    it.dayOfWeek.value in payload.daysOfWeek && it.toInstant().isAfter(after)
                }
                ?.toInstant()
        }
    }

    private fun candidate(now: ZonedDateTime, time: LocalTime, plusDays: Long): ZonedDateTime =
        now.toLocalDate()
            .plusDays(plusDays)
            .atTime(time)
            .atZone(now.zone)
}
