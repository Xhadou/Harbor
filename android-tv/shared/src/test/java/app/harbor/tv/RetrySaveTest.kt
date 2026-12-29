package app.harbor.tv

import kotlinx.coroutines.test.currentTime
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

@OptIn(kotlinx.coroutines.ExperimentalCoroutinesApi::class)
class RetrySaveTest {
    private val waits = longArrayOf(0, 5_000, 20_000, 60_000)

    @Test fun firstTrySucceedsAtOnce() = runTest {
        var tries = 0
        assertTrue(retrySave(waits, { true }) { tries++; true })
        assertEquals(1, tries)
        assertEquals(0L, currentTime)
    }

    @Test fun timedOutSaveIsTriedAgainAfterTheWaits() = runTest {
        var tries = 0
        assertTrue(retrySave(waits, { true }) { ++tries == 3 })
        assertEquals(3, tries)
        assertEquals(25_000L, currentTime)
    }

    @Test fun givesUpAfterTheLastWait() = runTest {
        var tries = 0
        assertFalse(retrySave(waits, { true }) { tries++; false })
        assertEquals(4, tries)
    }

    @Test fun newerSaveStopsTheRetry() = runTest {
        var tries = 0
        var newer = false
        assertFalse(retrySave(waits, { !newer }) { tries++; newer = true; false })
        assertEquals(1, tries)
    }
}

class WriteThenRefreshTest {
    @Test fun theListIsRefreshedAfterAWrite() = kotlinx.coroutines.test.runTest {
        val log = mutableListOf<String>()
        writeThenRefresh({ log += "write" }, { log += "refresh" }, { log += "failed" })
        assertEquals(listOf("write", "refresh"), log)
    }

    @Test fun theListIsRefreshedEvenWhenTheWriteFails() = kotlinx.coroutines.test.runTest {
        val log = mutableListOf<String>()
        writeThenRefresh({ throw networkFailure() }, { log += "refresh" }, { log += "failed" })
        assertEquals(listOf("failed", "refresh"), log)
    }

    @Test fun aFailingRefreshIsReportedToo() = kotlinx.coroutines.test.runTest {
        val seen = mutableListOf<Throwable>()
        writeThenRefresh({}, { error("no shelf") }, { seen += it })
        assertEquals(1, seen.size)
    }
}
