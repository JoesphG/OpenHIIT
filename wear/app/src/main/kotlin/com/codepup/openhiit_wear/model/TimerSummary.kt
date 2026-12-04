package com.codepup.openhiit_wear.model

import org.json.JSONObject
import kotlin.math.roundToInt

/** A saved timer on the phone, as offered on the watch's start list. */
data class TimerSummary(
    val id: String,
    val name: String,
    /** ARGB, as the phone stores it. */
    val color: Int,
    /** Seconds. */
    val totalTime: Int,
    val activeIntervals: Int,
    val sets: Int,
    val workTime: Int,
    val restTime: Int,
) {
    /** "3 sets · 20/20s · 11 min". */
    val details: String
        get() = listOfNotNull(
            if (sets > 1) "$sets sets" else null,
            "$workTime/${restTime}s",
            if (totalTime >= 60) "${(totalTime / 60.0).roundToInt()} min" else "${totalTime}s",
        ).joinToString(" · ")

    companion object {
        fun fromJson(json: JSONObject) = TimerSummary(
            id = json.optString("id"),
            name = json.optString("name"),
            // Sent as an unsigned 32-bit number, so read it as a long.
            color = json.optLong("color", 0xFF2196F3).toInt(),
            totalTime = json.optInt("totalTime"),
            activeIntervals = json.optInt("activeIntervals"),
            sets = json.optInt("sets", 1),
            workTime = json.optInt("workTime"),
            restTime = json.optInt("restTime"),
        )

        /** Parses the phone's published timer list, or an empty list for bad data. */
        fun parseList(source: String?): List<TimerSummary> {
            if (source.isNullOrEmpty()) {
                return emptyList()
            }
            return try {
                val timers = JSONObject(source).getJSONArray("timers")
                (0 until timers.length()).map { fromJson(timers.getJSONObject(it)) }
            } catch (e: Exception) {
                emptyList()
            }
        }
    }
}
