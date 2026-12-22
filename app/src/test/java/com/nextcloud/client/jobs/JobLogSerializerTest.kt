/*
 * Nextcloud - Android Client
 *
 * SPDX-FileCopyrightText: 2026 Nextcloud GmbH and Nextcloud contributors
 * SPDX-License-Identifier: AGPL-3.0-or-later
 */
package com.nextcloud.client.jobs

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.Date

class JobLogSerializerTest {

    @Test
    fun entriesSurviveARoundTrip() {
        val entries = listOf(
            LogEntry(started = Date(STARTED), workerClass = "FileUploadWorker"),
            LogEntry(finished = Date(FINISHED), result = "Success", workerClass = "FileUploadWorker")
        )

        assertEquals(entries, JobLogSerializer.fromJson(JobLogSerializer.toJson(entries)))
    }

    @Test
    fun logWrittenWithA24HourClockIsDropped() {
        val json = """[{"started":"Dec 21, 2026 00:12:20","workerClass":"FileUploadWorker"}]"""

        assertTrue(JobLogSerializer.fromJson(json).isEmpty())
    }

    @Test
    fun logWrittenWithA12HourClockIsDropped() {
        val json = """[{"started":"Dec 21, 2026 12:12:20 AM","workerClass":"FileUploadWorker"}]"""

        assertTrue(JobLogSerializer.fromJson(json).isEmpty())
    }

    @Test
    fun malformedLogIsDropped() {
        assertTrue(JobLogSerializer.fromJson("not json").isEmpty())
        assertTrue(JobLogSerializer.fromJson("").isEmpty())
    }

    companion object {
        private const val STARTED = 1_798_000_000_123L
        private const val FINISHED = 1_798_000_005_456L
    }
}
