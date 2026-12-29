package app.harbor.core

import androidx.test.platform.app.InstrumentationRegistry
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement

/** The Mac's expected answers, from the test app's own files. */
object Fixtures {
    fun json(name: String): JsonElement =
        InstrumentationRegistry.getInstrumentation().context.assets.open("$name.json").bufferedReader().use { Json.parseToJsonElement(it.readText()) }
}
