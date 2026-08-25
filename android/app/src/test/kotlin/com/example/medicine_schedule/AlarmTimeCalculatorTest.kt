package com.example.medicine_schedule

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Test
import java.time.Instant

class AlarmTimeCalculatorTest {
    @Test
    fun dailyAlarmRollsToTomorrowAfterLocalTimePasses() {
        val payload = alarm(
            recurrence = AlarmPayload.Recurrence.DAILY,
            time = "09:30"
        )

        val next = AlarmTimeCalculator.nextTrigger(
            payload,
            Instant.parse("2026-08-06T10:00:00Z")
        )

        assertEquals(Instant.parse("2026-08-07T09:30:00Z"), next)
    }

    @Test
    fun weeklyAlarmSelectsNextConfiguredIsoWeekday() {
        val payload = alarm(
            recurrence = AlarmPayload.Recurrence.WEEKLY,
            time = "08:00",
            days = setOf(1, 5)
        )

        val next = AlarmTimeCalculator.nextTrigger(
            payload,
            Instant.parse("2026-08-06T10:00:00Z")
        )

        assertEquals(Instant.parse("2026-08-07T08:00:00Z"), next)
    }

    @Test
    fun recurrenceAndSnoozeUseDifferentPendingIntentIdentities() {
        assertNotEquals(
            AlarmScheduler.requestCode("dose-42", "recurrence"),
            AlarmScheduler.requestCode("dose-42", "snooze")
        )
    }

    @Test
    fun alarmPayloadKeepsMedicineSpecificAudioPath() {
        val payload = AlarmPayload.fromMap(
            mapOf(
                "id" to "dolo-8am",
                "medicine" to "Dolo",
                "localTime" to "08:00",
                "zoneId" to "Asia/Kolkata",
                "recurrence" to "daily",
                "audioPath" to "/data/user/0/app/files/dolo.m4a"
            )
        )

        assertEquals("/data/user/0/app/files/dolo.m4a", payload.audioPath)
    }

    private fun alarm(
        recurrence: AlarmPayload.Recurrence,
        time: String,
        days: Set<Int> = emptySet()
    ) = AlarmPayload(
        id = "test",
        medicine = "Test medicine",
        dosage = "1 tablet",
        localTime = time,
        zoneId = "UTC",
        recurrence = recurrence,
        daysOfWeek = days
    )
}
