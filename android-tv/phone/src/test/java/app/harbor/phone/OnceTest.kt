package app.harbor.phone

import androidx.compose.foundation.lazy.LazyItemScope
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.runtime.Composable
import app.harbor.phone.look.Once
import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class OnceTest {
    /** A list as Compose keeps it: it ends the app where a key comes a second time. */
    private class Strict : LazyListScope {
        val keys = mutableListOf<Any>()
        private fun take(key: Any?) {
            if (key == null) return
            require(key !in keys) { "Key \"$key\" was already used" }
            keys += key
        }
        override fun item(key: Any?, contentType: Any?, content: @Composable LazyItemScope.() -> Unit) = take(key)
        override fun items(count: Int, key: ((Int) -> Any)?, contentType: (Int) -> Any?, itemContent: @Composable LazyItemScope.(Int) -> Unit) = repeat(count) { take(key?.invoke(it)) }
        override fun stickyHeader(key: Any?, contentType: Any?, content: @Composable LazyItemScope.(Int) -> Unit) = take(key)
    }

    @Test fun `a key that comes twice gets a row of its own, and all others stay as they are`() {
        val list = Strict()
        Once(list).run {
            // Two lists of one name, and one without a name.
            for (name in listOf("Completed", "", "Completed")) {
                item("head-$name") {}
                items(3, { listOf("tt1", "tt2", "tt1")[it] }) {}
            }
            item {}
            items(2) {}
        }
        assertEquals(12, list.keys.toSet().size)
        assertEquals(listOf<Any>("head-Completed", "tt1", "tt2", "tt1 again 2", "head-", "tt1 again 3", "tt2 again 2", "tt1 again 4", "head-Completed again 2"), list.keys.take(9))
    }

    @Test fun `every list of the phone goes through it`() {
        val bare = Regex("""foundation\.(lazy\.(Lazy(Column|Row)\b|grid|staggered)|pager\.\w+Pager\([^)]*key)""")
        val files = File("src/main/java").walk().filter { it.extension == "kt" && it.name != "Once.kt" }.toList()
        assertTrue(files.size > 100)
        assertEquals(emptyList<String>(), files.filter { f -> f.readLines().any { bare.containsMatchIn(it) } }.map { it.name })
    }
}
