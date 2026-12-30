package app.harbor.core.picker

import app.harbor.core.streams.AddonStream
import app.harbor.core.streams.at
import app.harbor.core.streams.looseDouble
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import java.util.Locale

/**
 * The sources that turned out dead or a placeholder, on this device: what starts by itself passes them over until
 * their time is up (dead-streams.ts).
 */
class DeadSources(private val store: Store, private val now: () -> Long = System::currentTimeMillis) {
    private fun read(): Map<String, JsonElement> {
        val now = now()
        return store.objectAt(key).filterValues { v -> v.at("ts").looseDouble?.let { now - it <= (v.at("ttl").looseDouble ?: usual) } == true }
    }

    private fun write(all: Map<String, JsonElement>) = store.set(key, JsonObject(all).toString())

    @Synchronized fun mark(s: AddonStream, reason: String, ttl: Long = failed) {
        val name = name(s) ?: return
        write(read() + (name to JsonObject(mapOf("ts" to JsonPrimitive(now()), "reason" to JsonPrimitive(reason), "ttl" to JsonPrimitive(ttl)))))
    }

    /** Played after all. */
    @Synchronized fun clear(s: AddonStream) {
        val all = read()
        val name = name(s)
        if (name != null && name in all) write(all - name)
    }

    /** Every one gets another chance. */
    fun clearAll() = store.remove(key)
    val count: Int get() = read().size

    /** Those of now, read once for a whole list. */
    val list: List get() = List(read().keys)

    class List internal constructor(private val names: Set<String>) {
        constructor() : this(emptySet())

        fun has(s: AddonStream): Boolean {
            if (names.isEmpty()) return false
            val name = name(s) ?: return false
            return name in names || s.infoHash?.let { "h:${it.lowercase(Locale.ROOT)}:" in names } == true
        }
    }

    companion object {
        /** Failed before the first picture, or a placeholder in place of the film. */
        const val failed = 4 * 60 * 60 * 1000L
        private const val usual = 7 * 24 * 60 * 60 * 1000.0
        private const val key = "sources.dead"

        /** A link can hold an addon's key, so only its digest is kept. */
        private fun name(s: AddonStream): String? = when {
            !s.infoHash.isNullOrEmpty() -> "h:${s.infoHash.lowercase(Locale.ROOT)}:${s.fileIdx?.toLong() ?: ""}"
            !s.url.isNullOrEmpty() -> "u:" + sha256(s.url).take(32)
            s.addonId.isNotEmpty() && !s.title.isNullOrEmpty() -> "t:${s.addonId}:${s.title}"
            else -> null
        }
    }
}
