package app.harbor.tv

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** How one step of a page gives way to the next. */
class StepsTest {
    @Test fun aStepLeavesToTheSideItWasReadFromAndTurnsRoundWhereItIs() {
        val steps = Steps("name", 0)
        assertFalse(steps.moved)
        steps.turn("password", 1)
        fun at() = steps.up.associate { it.page to it.at }
        assertEquals(mapOf<Any, Float>("name" to -1f, "password" to 0f), at()); assertEquals(1f, steps.up.last().from); assertTrue(steps.moved)
        // Back before it was through: the same one comes back, no second one.
        steps.turn("name", 0)
        assertEquals(mapOf<Any, Float>("name" to 0f, "password" to 1f), at())
        steps.turn("name", 0)
        steps.settle()
        assertEquals(mapOf<Any, Float>("name" to 0f), at())
        // A way back to one that is long gone comes from the other side.
        steps.turn("key", 3); steps.settle(); steps.turn("password", 1)
        assertEquals(-1f, steps.up.last().from); assertEquals(1f, at()["key"])
    }
}
