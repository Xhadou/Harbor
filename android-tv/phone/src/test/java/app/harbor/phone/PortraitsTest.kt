package app.harbor.phone

import app.harbor.core.library.LocalStore
import app.harbor.core.titles.Textless
import app.harbor.phone.look.Portraits
import app.harbor.tv.Meta
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class PortraitsTest {
    @Test fun picturesLearntTogetherAreWrittenOnce() = runTest {
        var written = 0
        val memory = Memory()
        val store = object : LocalStore by memory {
            override fun set(value: String, key: String) { written++; memory.set(value, key) }
        }
        fun film(n: Int) = Meta(id = "tt$n", type = "movie", name = "Film $n")
        val portraits = Portraits(store, this, { true }, { Textless("tall ${it.id}", "wide") })
        repeat(20) { portraits.look(film(it)) }
        advanceUntilIdle()
        assertEquals(1, written)
        // The next launch has them all.
        val next = Portraits(store, this, { true }, { Textless("late", "") })
        repeat(20) { assertEquals("tall tt$it", next.picture(film(it))!!.url) }
        portraits.look(film(30))
        advanceUntilIdle()
        assertEquals(2, written)
    }
}
