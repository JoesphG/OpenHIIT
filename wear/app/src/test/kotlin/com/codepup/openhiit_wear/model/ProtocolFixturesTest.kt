package com.codepup.openhiit_wear.model

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Reads the phone's real messages from protocol/fixtures, so a change on the
 * phone's side breaks these tests too. The expected values are listed in
 * protocol/README.md.
 */
class ProtocolFixturesTest {
    private fun fixture(name: String): String =
        checkNotNull(javaClass.classLoader!!.getResource(name)) { "No fixture $name" }.readText()

    private fun run(name: String): RunSnapshot =
        checkNotNull(RunSnapshot.parse(fixture(name))) { "$name didn't parse" }

    @Test
    fun `should read every interval of the run`() {
        val run = run("run_active.json")
        assertEquals("Sets Tester", run.name)
        assertEquals("run-1", run.runId)
        assertEquals(
            listOf(
                "Get Ready", "Push-ups", "Rest", "Squats",
                "Rest between sets", "Push-ups", "Rest", "Squats",
            ),
            run.intervals.map { it.action },
        )
        assertEquals(listOf(10, 10, 5, 10, 30, 10, 5, 10), run.intervals.map { it.seconds })
        assertEquals(90_000L, run.totalMs)
    }

    @Test
    fun `should show where an active run is when sent`() {
        val run = run("run_active.json")
        val position = run.positionAt(run.sentAt)
        val interval = run.intervals[position.index]

        assertEquals(3, position.index)
        assertEquals("Squats", interval.action)
        assertEquals("2 of 2", interval.intervalLabel)
        assertEquals("Set 1/2", interval.setLabel)
        assertEquals("2 of 2 · Set 1/2", interval.detail)
        // 7.5s rounds up, as on the phone.
        assertEquals(8L, position.remainingSeconds)
        assertEquals(27_500L, position.elapsedTotalMs)
        assertFalse(position.done)
        assertFalse(run.isStale(position))
    }

    @Test
    fun `should count down to the rest between sets`() {
        val run = run("run_active.json")
        val position = run.positionAt(run.sentAt + 10_000)
        val interval = run.intervals[position.index]

        assertEquals(4, position.index)
        assertEquals("Rest between sets", interval.action)
        assertEquals("Break", interval.kind)
        assertEquals("Next: Set 2/2", interval.setLabel)
        assertEquals(27_500L, position.remainingMs)
        assertFalse(run.isStale(position))
    }

    @Test
    fun `should treat a run two intervals ahead of the phone as stale`() {
        val run = run("run_active.json")
        // 7.5s of Squats and 30s of rest later, into the next Push-ups.
        val position = run.positionAt(run.sentAt + 38_000)
        assertEquals(5, position.index)
        assertTrue(run.isStale(position))
    }

    @Test
    fun `should measure how far the phone is from the last snapshot`() {
        val run = run("run_active.json")
        val onTime = run.copy(index = 4, remainingMs = 27_500, sentAt = run.sentAt + 10_000)
        assertEquals(0L, onTime.driftFrom(run))
        // Half a second behind: the phone's timer lost time to late ticks.
        val behind = onTime.copy(remainingMs = 28_000)
        assertEquals(-500L, behind.driftFrom(run))
        assertEquals(null, run("run_paused.json").driftFrom(run))
        assertEquals(null, onTime.copy(runId = "run-2").driftFrom(run))
    }

    @Test
    fun `should hold a paused run`() {
        val run = run("run_paused.json")
        assertTrue(run.paused)
        for (later in listOf(0L, 10_000L, 3_600_000L)) {
            val position = run.positionAt(run.sentAt + later)
            assertEquals(4, position.index)
            assertEquals(26_000L, position.remainingMs)
            assertFalse(run.isStale(position))
        }
        assertEquals(null, run.endsAt)
    }

    @Test
    fun `should finish at the end of the run`() {
        val run = run("run_active.json")
        // 7.5s + 30s + 10s + 5s + 10s left.
        assertEquals(run.sentAt + 62_500, run.endsAt)
        val position = run.positionAt(run.sentAt + 62_500)
        assertTrue(position.done)
        assertEquals(7, position.index)
        assertEquals(90_000L, position.elapsedTotalMs)
    }

    @Test
    fun `should read an ended run`() {
        val run = run("run_ended.json")
        assertFalse(run.active)
        assertTrue(run.positionAt(run.sentAt).done)
    }

    @Test
    fun `should describe the phone's timers`() {
        val timers = TimerSummary.parseList(fixture("timers.json"))
        assertEquals(listOf("Tabata", "20/20 x 3"), timers.map { it.name })
        assertEquals("20/10s · 11 min", timers[0].details)
        assertEquals("3 sets · 20/20s · 11 min", timers[1].details)
        assertEquals(0xFF4CAF50.toInt(), timers[0].color)
        assertEquals(0xFF2196F3.toInt(), timers[1].color)
    }

    @Test
    fun `should ignore bad data`() {
        assertEquals(null, RunSnapshot.parse(null))
        assertEquals(null, RunSnapshot.parse("not json"))
        assertEquals(emptyList<TimerSummary>(), TimerSummary.parseList("{}"))
        assertNotNull(RunSnapshot.parse("{}"))
    }
}
