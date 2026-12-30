package app.harbor.core.titles

import app.harbor.tv.Meta
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

/** What TMDB has of a title beyond its cast: its number there, and the facts under Details. Kept for the run. */
class TitleBook(private val tmdb: TmdbAsk, private val language: String = "", private val region: String = "US") {
    private val numbers = java.util.concurrent.ConcurrentHashMap<String, Pair<String, String>>()
    private val facts = java.util.concurrent.ConcurrentHashMap<String, TitleFacts>()
    private val turns = java.util.concurrent.ConcurrentHashMap<String, Mutex>()

    /** "movie" or "tv", and its number; null where TMDB doesn't know it or couldn't be asked. */
    suspend fun number(m: Meta): Pair<String, String>? {
        tmdbId(m.id)?.let { return it }
        val tt = (m.imdb_id ?: m.id).takeIf { it.startsWith("tt") }?.substringBefore(':') ?: return null
        val kind = if (m.type == "movie") "movie" else "tv"
        numbers["$kind $tt"]?.let { return it.takeIf { (_, n) -> n.isNotEmpty() } }
        val found = tmdb.get("find/$tt", mapOf("external_source" to "imdb_id")) ?: return null
        // One it doesn't know is kept as well, and not asked for again.
        val n = found.objects("${kind}_results").firstOrNull()?.get("id").int?.toString()
        numbers["$kind $tt"] = kind to n.orEmpty()
        return n?.let { kind to it }
    }

    suspend fun facts(m: Meta): TitleFacts? {
        val (kind, n) = number(m) ?: return null
        // The page's parts ask for them at the same time.
        return turns.getOrPut("$kind $n") { Mutex() }.withLock { facts["$kind $n"] ?: ask(kind, n) }
    }

    private suspend fun ask(kind: String, n: String): TitleFacts? {
        val more = mapOf("append_to_response" to (if (kind == "tv") "aggregate_credits,watch/providers" else "credits,watch/providers"))
        val raw = tmdb.get("$kind/$n", if (language.isEmpty()) more else more + ("language" to language)) ?: return null
        return TitleFacts.from(raw, kind, region).also { facts["$kind $n"] = it }
    }
}
