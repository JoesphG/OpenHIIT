package com.codepup.openhiit_wear.model

import org.json.JSONObject
import kotlin.math.roundToLong

/** One interval of a run, with labels precomputed by the phone. */
data class WearInterval(
    val action: String,
    val seconds: Int,
    /** Position among the set's exercises, or 0 for rests. */
    val interval: Int,
    val total: Int,
    /** For a rest between sets, the set that follows. */
    val set: Int,
    val totalSets: Int,
    /** The phone's interval name ("Rest", "Break", "Get Ready", ...), for colour. */
    val kind: String,
) {
    val isRestBetweenSets: Boolean get() = action == "Rest between sets"

    /** "2 of 3", or empty for rests. */
    val intervalLabel: String get() = if (interval > 0) "$interval of $total" else ""

    /** "Set 2/4", "Next: Set 3/4" on the rest between sets, or empty for one set. */
    val setLabel: String
        get() = when {
            totalSets <= 1 -> ""
            isRestBetweenSets -> "Next: Set $set/$totalSets"
            else -> "Set $set/$totalSets"
        }

    /** The interval and set labels together, as shown under the name. */
    val detail: String
        get() = listOf(intervalLabel, setLabel).filter { it.isNotEmpty() }.joinToString(" · ")

    companion object {
        fun fromJson(json: JSONObject) = WearInterval(
            action = json.optString("action"),
            seconds = json.optInt("seconds"),
            interval = json.optInt("interval"),
            total = json.optInt("total"),
            set = json.optInt("set", 1),
            totalSets = json.optInt("totalSets", 1),
            kind = json.optString("kind"),
        )
    }
}

/** Where a run is at a given moment. */
data class RunPosition(
    val index: Int,
    val remainingMs: Long,
    val elapsedTotalMs: Long,
    val totalMs: Long,
    val done: Boolean,
) {
    /**
     * Whole seconds left in the interval, rounded like the phone's display so
     * the two show the same number.
     */
    val remainingSeconds: Long get() = (remainingMs / 1000.0).roundToLong()
}

/**
 * A run published by the phone: its intervals plus where it was when sent.
 *
 * The watch counts down locally from [sentAt], so the phone only publishes
 * when the interval or pause state changes. Times are in milliseconds on the
 * phone's clock.
 */
data class RunSnapshot(
    val runId: String,
    val active: Boolean,
    val name: String,
    val paused: Boolean,
    val index: Int,
    val remainingMs: Long,
    val sentAt: Long,
    val intervals: List<WearInterval>,
) {
    val totalMs: Long get() = intervals.sumOf { it.seconds * 1000L }

    /** When the countdown reaches the end, or null while paused or over. */
    val endsAt: Long?
        get() {
            if (!active || paused || index >= intervals.size) {
                return null
            }
            return sentAt + remainingMs + laterMs(index)
        }

    private fun laterMs(index: Int): Long =
        intervals.drop(index + 1).sumOf { it.seconds * 1000L }

    /** Works out the current interval and time left at [now]. */
    fun positionAt(now: Long): RunPosition {
        val totalMs = totalMs
        if (!active || intervals.isEmpty() || index >= intervals.size) {
            return RunPosition(
                index = (intervals.size - 1).coerceAtLeast(0),
                remainingMs = 0,
                elapsedTotalMs = totalMs,
                totalMs = totalMs,
                done = true,
            )
        }
        var current = index
        var remaining = remainingMs
        if (!paused) {
            remaining -= (now - sentAt).coerceAtLeast(0)
            while (remaining <= 0 && current < intervals.size - 1) {
                current++
                remaining += intervals[current].seconds * 1000L
            }
        }
        val done = remaining <= 0
        if (done) {
            remaining = 0
        }
        return RunPosition(
            index = current,
            remainingMs = remaining,
            elapsedTotalMs = (totalMs - remaining - laterMs(current)).coerceIn(0, totalMs),
            totalMs = totalMs,
            done = done,
        )
    }

    /**
     * Whether the phone has gone quiet. It publishes on every interval change,
     * so if the local countdown gets two intervals ahead of the last snapshot,
     * the phone app has most likely closed mid-run.
     */
    fun isStale(position: RunPosition): Boolean =
        !paused && !position.done && position.index >= index + 2

    /**
     * How far this snapshot is from where [previous] predicted the run would
     * be when this one was sent, in milliseconds of the run: positive when
     * the phone is ahead of the prediction, negative when behind. Null when
     * they aren't the same running run.
     */
    fun driftFrom(previous: RunSnapshot): Long? {
        if (previous.runId != runId || !active || !previous.active || paused || previous.paused) {
            return null
        }
        return positionAt(sentAt).elapsedTotalMs - previous.positionAt(sentAt).elapsedTotalMs
    }

    /** A copy frozen at [position], to pause at once before the phone confirms. */
    fun pausedAt(position: RunPosition, now: Long): RunSnapshot =
        copy(paused = true, index = position.index, remainingMs = position.remainingMs, sentAt = now)

    companion object {
        fun fromJson(json: JSONObject): RunSnapshot {
            val intervals = json.optJSONArray("intervals")
            return RunSnapshot(
                runId = json.optString("runId"),
                active = json.optBoolean("active"),
                name = json.optString("name"),
                paused = json.optBoolean("paused"),
                index = json.optInt("index"),
                remainingMs = json.optLong("remainingMs"),
                sentAt = json.optLong("sentAt"),
                intervals = if (intervals == null) {
                    emptyList()
                } else {
                    (0 until intervals.length()).map {
                        WearInterval.fromJson(intervals.getJSONObject(it))
                    }
                },
            )
        }

        /** Parses a published snapshot, or null for missing or bad data. */
        fun parse(source: String?): RunSnapshot? {
            if (source.isNullOrEmpty()) {
                return null
            }
            return try {
                fromJson(JSONObject(source))
            } catch (e: Exception) {
                null
            }
        }
    }
}

/** Formats milliseconds as m:ss, or h:mm:ss when an hour or longer. */
fun formatClock(ms: Long): String {
    val totalSeconds = (ms + 999) / 1000
    val hours = totalSeconds / 3600
    val minutes = totalSeconds % 3600 / 60
    val seconds = (totalSeconds % 60).toString().padStart(2, '0')
    return if (hours > 0) {
        "$hours:${minutes.toString().padStart(2, '0')}:$seconds"
    } else {
        "$minutes:$seconds"
    }
}

/** The big countdown: plain seconds under a minute, m:ss above. */
fun formatCountdown(seconds: Long): String =
    if (seconds < 60) "$seconds" else formatClock(seconds * 1000)
