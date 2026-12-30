package app.harbor.tv

import okhttp3.ResponseBody.Companion.asResponseBody
import okhttp3.ResponseBody.Companion.toResponseBody
import okio.Buffer
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.IOException

class NetTest {
    @Test fun anAnswerLongerThanIsTakenCountsAsNone() {
        assertEquals("12345", "12345".toResponseBody().text(5))
        assertEquals("123456", "123456".toResponseBody().text(null))
        // One that doesn't say how long it is, too; and it isn't read to its end.
        val long = Buffer().writeUtf8("1".repeat(100_000))
        assertTrue(runCatching { long.asResponseBody(null, -1).text(5) }.exceptionOrNull() is IOException)
    }
}
