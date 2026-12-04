package com.codepup.openhiit_wear.model

/** What the watch shows. */
sealed interface WatchScreen {
    /** No timers from the phone yet. */
    data object Waiting : WatchScreen

    /** The phone's timers, to start one. */
    data object Timers : WatchScreen

    /** A run in progress. */
    data class Run(val snapshot: RunSnapshot, val position: RunPosition) : WatchScreen

    /** A run that just finished on its own. */
    data class Done(val name: String, val totalMs: Long) : WatchScreen
}

/**
 * The watch's state, fed by what the phone publishes and the user's taps.
 * Plain Kotlin, so it is tested against the phone's messages in
 * protocol/fixtures.
 *
 * The phone stays the source of truth; the watch counts down locally from its
 * last snapshot. Times are milliseconds on the phone's clock.
 */
class WatchState {
    var snapshot: RunSnapshot? = null
        private set
    var timers: List<TimerSummary> = emptyList()
        private set

    /** The timer waiting for the phone to start it. */
    var startingId: String? = null
        private set
    private var startRequestedAt: Long? = null
    private var startFailedAt: Long? = null

    // A run ended from the watch, ignored until the phone confirms it's over.
    private var stoppedRunId: String? = null

    // A run that finished, for the "Done!" screen after the phone says it's over.
    private var finished: Finished? = null

    private data class Finished(val name: String, val totalMs: Long, val at: Long)

    fun receiveTimers(json: String?) {
        timers = TimerSummary.parseList(json)
    }

    fun receiveRun(json: String?, now: Long) {
        val new = RunSnapshot.parse(json)
        if (new != null && new.active && new.runId == stoppedRunId) {
            return
        }
        val old = snapshot
        if (old != null && old.active && new != null && !new.active &&
            new.runId == old.runId && old.runId != stoppedRunId
        ) {
            // The phone ended the run. If the countdown here had (nearly) run
            // out, it finished rather than being stopped, so say so.
            val position = old.positionAt(now)
            val nearlyDone = position.index == old.intervals.size - 1 &&
                position.remainingMs < NEARLY_DONE_MS
            if (position.done || nearlyDone) {
                finished = Finished(old.name, old.totalMs, now)
            }
        }
        snapshot = new
        if (new != null && new.active) {
            startingId = null
            startFailedAt = null
            finished = null
        }
    }

    /**
     * Asks to start [timer]. Returns whether to send the start to the phone;
     * only one start waits at a time.
     */
    fun requestStart(timer: TimerSummary, now: Long): Boolean {
        if (startingId != null) {
            return false
        }
        startingId = timer.id
        startRequestedAt = now
        startFailedAt = null
        return true
    }

    /** Freezes the run at once when pausing; the phone's next snapshot confirms it. */
    fun pause(now: Long) {
        val current = snapshot ?: return
        if (!current.paused) {
            snapshot = current.pausedAt(current.positionAt(now), now)
        }
    }

    /** Ends the run, as the phone's back button does, and goes back to the timer list. */
    fun stop() {
        stoppedRunId = snapshot?.runId
        snapshot = null
        finished = null
    }

    /** Gives up on a start the phone never answered with a run. */
    fun tick(now: Long) {
        val requestedAt = startRequestedAt
        if (startingId != null && requestedAt != null && now - requestedAt > START_TIMEOUT_MS) {
            startingId = null
            startFailedAt = now
        }
    }

    /** Whether to show that the last start didn't reach the phone. */
    fun showsStartHint(now: Long): Boolean {
        val at = startFailedAt ?: return false
        return now - at < HINT_DURATION_MS
    }

    fun screen(now: Long): WatchScreen {
        val current = snapshot
        if (current != null && current.active) {
            val position = current.positionAt(now)
            if (position.done) {
                val endedAt = current.endsAt ?: now
                if (now - endedAt < DONE_SHOWN_FOR_MS) {
                    return WatchScreen.Done(current.name, current.totalMs)
                }
                return idle()
            }
            if (!current.isStale(position)) {
                return WatchScreen.Run(current, position)
            }
        }
        val done = finished
        if (done != null && now - done.at < DONE_SHOWN_FOR_MS) {
            return WatchScreen.Done(done.name, done.totalMs)
        }
        return idle()
    }

    private fun idle(): WatchScreen = if (timers.isEmpty()) WatchScreen.Waiting else WatchScreen.Timers

    companion object {
        /**
         * A start request waits this long for the phone's run before giving up.
         * The phone app may have to launch first, so allow for a cold start.
         */
        const val START_TIMEOUT_MS = 15_000L

        /** How long the "couldn't start" hint stays up. */
        const val HINT_DURATION_MS = 6_000L

        /** How long "Done!" shows after a run finishes. */
        const val DONE_SHOWN_FOR_MS = 8_000L

        private const val NEARLY_DONE_MS = 1_500L
    }
}
