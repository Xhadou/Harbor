package app.harbor.core.debrid

import app.harbor.core.streams.AddonStream
import app.harbor.core.streams.DebridHoldings
import app.harbor.core.streams.DebridSlug
import app.harbor.core.streams.EpisodeHint
import app.harbor.core.streams.ParsedStream
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch

/**
 * A profile's services, asked together: what they hold, and which of them plays a source
 * (streams/resolve.ts, debrid/playback-preparation.ts, streams/pipeline.ts).
 */
class DebridDesk(val services: List<DebridService> = emptyList(), private val now: () -> Long = System::currentTimeMillis) {
    /** By the keys the profile has, in the released app's order. */
    constructor(keys: Map<DebridSlug, String>, http: DebridHttp) : this(
        DebridSlug.entries.mapNotNull { slug -> keys[slug]?.trim()?.takeIf { it.isNotEmpty() }?.let { slug.service(it, http) } },
    )

    val slugs: List<DebridSlug> get() = services.map { it.slug }
    val isEmpty: Boolean get() = services.isEmpty()

    /** The one that can be told to fetch what it doesn't hold. */
    val fetcher: DebridService? get() = services.firstOrNull { it.queues }

    // What they hold

    data class Trouble(val slug: DebridSlug, val code: String) {
        val words: String get() = DebridWords.trouble(slug, code)
        override fun toString() = "$slug ${DebridWords.forLog(code)}"
    }

    data class Libraries(val entries: Map<DebridSlug, List<DebridEntry>> = emptyMap(), val troubles: List<Trouble> = emptyList())

    suspend fun libraries(): Libraries = coroutineScope {
        val said = services.map { s ->
            async(Dispatchers.Default) { try { s.slug to Result.success(s.library()) } catch (f: DebridFailure) { s.slug to Result.failure(f) } }
        }.awaitAll()
        Libraries(
            said.mapNotNull { (slug, r) -> r.getOrNull()?.let { slug to it } }.toMap(),
            said.mapNotNull { (slug, r) -> (r.exceptionOrNull() as? DebridFailure)?.let { Trouble(slug, it.code) } },
        )
    }

    suspend fun holdings(of: List<AddonStream>, libraries: Libraries): List<DebridHoldings> = coroutineScope {
        val hashes = of.mapNotNull { it.infoHash?.lowercase()?.ifEmpty { null } }.distinct()
        services.map { s ->
            async {
                val own = libraries.entries[s.slug].orEmpty().map { it.hash }.filter { it.isNotEmpty() }.toSet()
                DebridHoldings(s.slug, if (hashes.isEmpty()) emptySet() else s.cached(hashes), own)
            }
        }.awaitAll()
    }

    // A link to play

    data class Tried(val slug: DebridSlug, val code: String) {
        override fun toString() = "$slug ${DebridWords.forLog(code)}"
    }

    data class Linked(val link: DebridLink, val by: DebridSlug)

    class Refused(val tried: List<Tried>) : Exception("no service gave a link: $tried") {
        val code: String get() = tried.lastOrNull()?.code ?: "all-debrids-failed"

        /** The service's own trouble, not this source's (picker-utils.ts `isDebridFailure`). */
        val isOutage: Boolean get() = code in outages || (tried.isNotEmpty() && tried.all { it.code in outages })

        private companion object {
            val outages = setOf("all-debrids-failed", "stub-or-error-video", "no-debrid-could-play", "timeout", "stalled", "error", "still-downloading")
        }
    }

    suspend fun link(s: ParsedStream, episode: EpisodeHint?): Linked {
        val hash = hashOf(s) ?: throw Refused(emptyList())
        val tried = mutableListOf<Tried>()
        val (holding, others) = services.partition { s.cached[it.slug] == true }
        for (d in holding + others) {
            try {
                val link = prepared(s, d, episode) ?: d.link(hash, fileOf(s), episode)
                if (isPlausible(link, s.size)) return Linked(link, d.slug)
                forget(s, d.slug, episode)
                tried += Tried(d.slug, "stub-or-error-video")
            } catch (f: DebridFailure) {
                currentCoroutineContext().ensureActive()
                tried += Tried(d.slug, f.code)
            }
        }
        throw Refused(tried)
    }

    // Asked for ahead

    private class Ready(val key: String, val link: DebridLink, val until: Long)

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
    private val lock = Any()
    private val ready = mutableListOf<Ready>()
    private val under = mutableMapOf<String, Deferred<DebridLink?>>()
    private val busy = mutableSetOf<DebridSlug>()
    private val starts = mutableListOf<Long>()

    /**
     * Links to the first two sources a service surely holds, so that Play doesn't wait for them.
     * Kept for two minutes; six a minute and thirty an hour at the most, for the services' sake.
     */
    suspend fun prepare(streams: List<ParsedStream>, episode: EpisodeHint?) {
        class Picked(val source: ParsedStream, val service: DebridService, val key: String)
        val picked = mutableListOf<Picked>()
        for (s in streams) {
            if (picked.size == 2) break
            if (!s.url.isNullOrEmpty()) continue
            val d = services.firstOrNull { holds(it.slug, s) } ?: continue
            val key = keyOf(s, d.slug, episode) ?: continue
            if (picked.none { it.key == key }) picked += Picked(s, d, key)
        }
        coroutineScope {
            for (list in picked.groupBy { it.service.slug }.values) launch { for (p in list) prepareOne(p.source, p.service, p.key, episode) }
        }
    }

    /** Goes on when nobody waits for it any more: Play may want the link a moment later. */
    private suspend fun prepareOne(s: ParsedStream, d: DebridService, key: String, episode: EpisodeHint?) {
        val hash = hashOf(s) ?: return
        val task = synchronized(lock) {
            if (kept(key) != null || key in under || d.slug in busy || !mayStart()) return
            busy += d.slug
            scope.async(start = CoroutineStart.LAZY) {
                var link: DebridLink? = null
                try {
                    link = d.link(hash, fileOf(s), episode)
                } catch (e: CancellationException) {
                    throw e
                } catch (_: Exception) {
                    // Play asks again and says why.
                } finally {
                    synchronized(lock) {
                        busy -= d.slug
                        under -= key
                        link?.let { ready += Ready(key, it, now() + 120_000) }
                        if (ready.size > 64) ready.removeAt(0)
                    }
                }
                link
            }.also { under[key] = it }
        }
        task.start()
        task.await()
    }

    private fun mayStart(): Boolean {
        val at = now()
        starts.removeAll { it < at - 3_600_000 }
        if (starts.size >= 30 || starts.count { it >= at - 60_000 } >= 6) return false
        starts += at
        return true
    }

    private fun kept(key: String): DebridLink? {
        val at = now()
        ready.removeAll { it.until <= at }
        return ready.firstOrNull { it.key == key }?.link
    }

    private suspend fun prepared(s: ParsedStream, d: DebridService, episode: EpisodeHint?): DebridLink? {
        val key = keyOf(s, d.slug, episode) ?: return null
        val task = synchronized(lock) { kept(key)?.let { return it }; under[key] }
        return task?.await()
    }

    /** A link that didn't play must not be given out again. */
    fun forget(s: ParsedStream, by: DebridSlug, episode: EpisodeHint?) {
        val key = keyOf(s, by, episode) ?: return
        synchronized(lock) { ready.removeAll { it.key == key } }
    }

    fun forget(s: ParsedStream, episode: EpisodeHint?) = services.forEach { forget(s, it.slug, episode) }

    internal companion object {
        private fun hashOf(s: ParsedStream): String? = s.infoHash?.trim()?.lowercase()?.ifEmpty { null }
        private fun fileOf(s: ParsedStream): Int? = s.fileIdx?.let { d -> d.toInt().takeIf { it.toDouble() == d } }

        private fun keyOf(s: ParsedStream, slug: DebridSlug, e: EpisodeHint?): String? =
            hashOf(s)?.let { listOf(slug.name, it, s.fileIdx ?: "", e?.season ?: "", e?.episode ?: "").joinToString("|") }

        private fun holds(slug: DebridSlug, s: ParsedStream) = s.cacheVerified[slug] == true || s.inLibrary[slug] == true

        /** Services answer some torrents with a short film that says why not. Its size gives it away. */
        fun isPlausible(link: DebridLink, expected: Double?): Boolean {
            val size = link.filesize ?: return true
            if (size <= 0) return true
            val short = 80.0 * 1024 * 1024
            if (size < short && (expected == null || expected > short)) return false
            return expected == null || expected <= 100 * 1024 * 1024 || size >= expected * 0.4
        }
    }
}
