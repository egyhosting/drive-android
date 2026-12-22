/*
 * Nextcloud - Android Client
 *
 * SPDX-FileCopyrightText: 2026 Nextcloud GmbH and Nextcloud contributors
 * SPDX-License-Identifier: AGPL-3.0-or-later
 */
package com.nextcloud.client.jobs

import com.google.gson.Gson
import com.google.gson.GsonBuilder
import com.google.gson.JsonParseException
import com.google.gson.JsonSyntaxException
import com.google.gson.TypeAdapter
import com.google.gson.reflect.TypeToken
import com.google.gson.stream.JsonReader
import com.google.gson.stream.JsonWriter
import com.owncloud.android.lib.common.utils.Log_OC
import java.util.Date

/**
 * Dates are stored as epoch milliseconds because Gson's default format follows the device's 12/24-hour setting, so
 * a log written under one setting cannot be parsed under the other.
 */
object JobLogSerializer {
    private const val TAG = "JobLogSerializer"

    private val gson: Gson = GsonBuilder().registerTypeAdapter(Date::class.java, EpochDateAdapter().nullSafe()).create()
    private val listType = object : TypeToken<List<LogEntry>>() {}.type

    @JvmStatic
    fun toJson(entries: List<LogEntry>): String = gson.toJson(entries)

    /**
     * Every worker reads this log before doing its job, so an unreadable log is dropped instead of failing the worker.
     */
    @JvmStatic
    fun fromJson(json: String): List<LogEntry> = try {
        gson.fromJson<List<LogEntry>?>(json, listType).orEmpty()
    } catch (e: JsonParseException) {
        Log_OC.w(TAG, "dropping unreadable job log: ${e.message}")
        emptyList()
    }

    private class EpochDateAdapter : TypeAdapter<Date>() {
        override fun write(writer: JsonWriter, value: Date) {
            writer.value(value.time)
        }

        override fun read(reader: JsonReader): Date = try {
            Date(reader.nextLong())
        } catch (e: NumberFormatException) {
            throw JsonSyntaxException(e)
        }
    }
}
