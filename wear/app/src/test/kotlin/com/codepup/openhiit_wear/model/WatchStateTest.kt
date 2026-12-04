package com.codepup.openhiit_wear.model

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class WatchStateTest {
    private fun fixture(name: String): String =
        checkNotNull(javaClass.classLoader!!.getResource(name)) { "No fixture $name" }.readText()

    private val active = fixture("run_active.json")
    private val paused = fixture("run_paused.json")
    private val ended = fixture("run_ended.json")
    private val timers = fixture("timers.json")
    private val sentAt = RunSnapshot.parse(active)!!.sentAt

    @Test
    fun `should wait for the phone until it sends timers`() {
        val state = WatchState()
        assertEquals(WatchScreen.Waiting, state.screen(sentAt))
        state.receiveTimers(timers)
        assertEquals(WatchScreen.Timers, state.screen(sentAt))
    }

    @Test
    fun `should show the phone's run`() {
        val state = WatchState()
        state.receiveRun(active, sentAt)
        val screen = state.screen(sentAt) as WatchScreen.Run
        assertEquals(3, screen.position.index)
    }

    @Test
    fun `should wait for the phone to start a timer, then give up`() {
        val state = WatchState()
        state.receiveTimers(timers)
        val tabata = state.timers[0]

        assertTrue(state.requestStart(tabata, sentAt))
        assertEquals("timer-tabata", state.startingId)
        // Only one start waits at a time.
        assertFalse(state.requestStart(state.timers[1], sentAt))

        state.tick(sentAt + WatchState.START_TIMEOUT_MS)
        assertEquals("timer-tabata", state.startingId)
        state.tick(sentAt + WatchState.START_TIMEOUT_MS + 1)
        assertEquals(null, state.startingId)
        assertTrue(state.showsStartHint(sentAt + WatchState.START_TIMEOUT_MS + 1))
        assertFalse(
            state.showsStartHint(sentAt + WatchState.START_TIMEOUT_MS + 1 + WatchState.HINT_DURATION_MS),
        )
    }

    @Test
    fun `should stop waiting once the phone's run arrives`() {
        val state = WatchState()
        state.receiveTimers(timers)
        state.requestStart(state.timers[1], sentAt - 2_000)
        state.receiveRun(active, sentAt)
        assertEquals(null, state.startingId)
        assertTrue(state.screen(sentAt) is WatchScreen.Run)
    }

    @Test
    fun `should pause at once`() {
        val state = WatchState()
        state.receiveRun(active, sentAt)
        state.pause(sentAt + 1_000)
        val screen = state.screen(sentAt + 60_000) as WatchScreen.Run
        assertTrue(screen.snapshot.paused)
        assertEquals(3, screen.position.index)
        assertEquals(6_500L, screen.position.remainingMs)
    }

    @Test
    fun `should follow the phone's paused run`() {
        val state = WatchState()
        state.receiveRun(paused, sentAt)
        val screen = state.screen(sentAt + 60_000) as WatchScreen.Run
        assertEquals(4, screen.position.index)
        assertEquals(26_000L, screen.position.remainingMs)
    }

    @Test
    fun `should ignore a stopped run until the phone confirms`() {
        val state = WatchState()
        state.receiveTimers(timers)
        state.receiveRun(active, sentAt)
        state.stop()
        assertEquals(WatchScreen.Timers, state.screen(sentAt))
        // A snapshot the phone sent before it got the stop.
        state.receiveRun(active, sentAt + 100)
        assertEquals(WatchScreen.Timers, state.screen(sentAt + 100))
        state.receiveRun(ended, sentAt + 200)
        assertEquals(WatchScreen.Timers, state.screen(sentAt + 200))
    }

    @Test
    fun `should say done when the run finishes`() {
        val state = WatchState()
        state.receiveTimers(timers)
        state.receiveRun(active, sentAt)
        val end = sentAt + 62_500
        assertEquals(WatchScreen.Done("Sets Tester", 90_000), state.screen(end))

        // The phone then says it's over.
        state.receiveRun(ended, end + 300)
        assertEquals(WatchScreen.Done("Sets Tester", 90_000), state.screen(end + 300))
        assertEquals(WatchScreen.Timers, state.screen(end + 300 + WatchState.DONE_SHOWN_FOR_MS))
    }

    @Test
    fun `should go back to the timers when the phone stops the run`() {
        val state = WatchState()
        state.receiveTimers(timers)
        state.receiveRun(active, sentAt)
        state.receiveRun(ended, sentAt + 5_000)
        assertEquals(WatchScreen.Timers, state.screen(sentAt + 5_000))
    }

    @Test
    fun `should drop a run the phone stopped updating`() {
        val state = WatchState()
        state.receiveTimers(timers)
        state.receiveRun(active, sentAt)
        assertEquals(WatchScreen.Timers, state.screen(sentAt + 38_000))
    }
}
