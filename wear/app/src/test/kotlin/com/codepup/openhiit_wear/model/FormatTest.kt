package com.codepup.openhiit_wear.model

import org.junit.Assert.assertEquals
import org.junit.Test

class FormatTest {
    @Test
    fun `should format clock times`() {
        assertEquals("0:00", formatClock(0))
        assertEquals("0:01", formatClock(1))
        assertEquals("1:30", formatClock(90_000))
        assertEquals("1:00:05", formatClock(3_605_000))
    }

    @Test
    fun `should show seconds alone under a minute`() {
        assertEquals("8", formatCountdown(8))
        assertEquals("59", formatCountdown(59))
        assertEquals("1:00", formatCountdown(60))
    }
}
