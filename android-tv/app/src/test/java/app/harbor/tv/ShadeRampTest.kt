package app.harbor.tv

import org.junit.Assert.assertEquals
import org.junit.Test

class ShadeRampTest {
    private val stops = floatArrayOf(0.2f, 1f, 0.4f, 0.5f, 0.8f, 0f)

    @Test
    fun `holds the end values outside the stops`() {
        assertEquals(1f, ramp(0f, stops), 1e-6f)
        assertEquals(0f, ramp(1f, stops), 1e-6f)
    }

    @Test
    fun `runs straight between two stops`() {
        assertEquals(0.75f, ramp(0.3f, stops), 1e-6f)
        assertEquals(0.5f, ramp(0.4f, stops), 1e-6f)
        assertEquals(0.25f, ramp(0.6f, stops), 1e-6f)
    }
}
