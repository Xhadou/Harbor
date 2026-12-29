package app.harbor.core

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import java.io.File

/** The Mac's expected answers. A missing file fails the test: a skipped one would look like a pass. */
object Fixtures {
    private val folder = File("../../macos/Harbor/Tests/HarborKitTests/Fixtures")

    fun json(name: String): JsonElement {
        val file = File(folder, "$name.json")
        check(file.isFile) { "No fixture at ${file.absolutePath}" }
        return Json.parseToJsonElement(file.readText())
    }
}
