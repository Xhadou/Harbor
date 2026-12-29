package app.harbor.tv

import android.content.SharedPreferences
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody

/*
 * PublicMetaDB (publicmetadb.com), connected with a key from its site: what is watched and how far
 * is told to it, and what was left part-way is read from it (PublicMetaDb.swift). The key is a
 * sign-in like the trackers' and lives where theirs do; it is never logged.
 */

/** A title, or an episode of it, as PublicMetaDB names it. */
@Serializable
data class PmdbTarget(
    val tmdb: Long? = null,
    val isMovie: Boolean,
    val season: Int? = null,
    val episode: Int? = null,
    /** Another site's number, where TMDB's isn't known: "imdb", "mal", "anilist". */
    val idType: String? = null,
    val idValue: String? = null,
) {
    internal val media: String get() = if (isMovie) "movie" else "tv"

    companion object {
        /** From an id as it stands (stremioIdToPmdbTarget): `tmdb:tv:5`, `tt1:1:2`, `mal:5`, `anilist:5`. */
        fun of(id: String, isMovie: Boolean, episode: Pair<Int, Int>? = null): PmdbTarget? {
            val parts = id.split(':')
            fun with(t: PmdbTarget, at: Int?): PmdbTarget {
                if (t.isMovie) return t
                val s = at?.let { parts.getOrNull(it)?.toIntOrNull() }
                val e = at?.let { parts.getOrNull(it + 1)?.toIntOrNull() }
                return if (s != null && e != null) t.copy(season = s, episode = e) else t.copy(season = episode?.first, episode = episode?.second)
            }
            return when (parts[0]) {
                "tmdb" -> {
                    val n = parts.getOrNull(2)?.toLongOrNull()?.takeIf { it > 0 } ?: return null
                    if (parts[1] != "movie" && parts[1] != "tv") null else with(PmdbTarget(n, parts[1] == "movie"), 3)
                }
                "mal", "anilist" -> parts.getOrNull(1)?.takeIf { it.toLongOrNull() != null }?.let { with(PmdbTarget(isMovie = isMovie, idType = parts[0], idValue = it), null) }
                else -> if (!IMDB.matches(parts[0])) null
                else with(PmdbTarget(isMovie = isMovie && parts.size < 3 && episode == null, idType = "imdb", idValue = parts[0]), 1)
            }
        }

        private val IMDB = Regex("tt\\d+")
    }
}

/** Where a playback was left, by PublicMetaDB. */
data class PmdbPlace(val id: String, val target: PmdbTarget, val pos: Long, val dur: Long, val title: String?, val poster: String?, val at: Long) {
    internal fun id(n: Long): String = "tmdb:${target.media}:$n"
}

/** An answer as [PublicMetaDb] takes it. */
internal class PmdbReply(val status: Int, val body: String = "", val retryAfter: Int? = null) {
    val ok get() = status in 200..299
    val json: JsonElement? get() = body.takeIf { it.isNotBlank() }?.let { runCatching { Parser.parseToJsonElement(it) }.getOrNull() }
}

/** The site's refusal. */
internal class PmdbRefused(val status: Int) : Exception("HTTP $status")

class PublicMetaDb internal constructor(
    private val trackers: Trackers,
    private val prefs: SharedPreferences,
    private val http: suspend (method: String, url: String, headers: Map<String, String>, body: String?) -> PmdbReply = ::overHttp,
    private val now: () -> Long = System::currentTimeMillis,
    private val sleep: suspend (Long) -> Unit = { delay(it) },
    /** Whether TMDB has all of a show's episodes in one season, where it can be asked. */
    private val oneSeason: suspend (Long) -> Boolean? = { null },
) {
    data class Session(internal val apiKey: String, val username: String?, internal val validatedAt: Long) {
        internal val stored: String
            get() = buildJsonObject { put("apiKey", apiKey); put("validatedAt", validatedAt); username?.let { put("username", it) } }.toString()

        /** Without the key, so it can't end up in a log. */
        override fun toString() = "Session(username=$username)"

        internal companion object {
            fun of(text: String?): Session? {
                val o = text?.let { runCatching { Parser.parseToJsonElement(it) }.getOrNull() }.obj() ?: return null
                return Session(o.string("apiKey") ?: return null, o.string("username"), o.long("validatedAt") ?: 0)
            }
        }
    }

    // ------------------------------------------------------------ the connection

    fun session(profile: String): Session? = Session.of(trackers.signin(profile, KEY))

    /** The profile's own connection from here on. False when the key isn't taken, or the site can't be reached. */
    suspend fun connect(profile: String, key: String, username: String?): Boolean {
        val clean = key.trim()
        if (clean.isEmpty() || !takes(clean)) return false
        trackers.connectOwn(profile, KEY, Session(clean, username?.trim()?.ifEmpty { null }, now()).stored)
        return true
    }

    /** Whether the key kept still works. */
    suspend fun verify(profile: String): Boolean = session(profile)?.let { takes(it.apiKey) } == true

    private suspend fun takes(key: String): Boolean = try {
        http("GET", "$SITE/api/external/ratings?tmdb_id=550&media_type=movie", headers(key), null).ok
    } catch (e: CancellationException) { throw e } catch (e: Exception) { false }

    fun disconnect(profile: String) {
        if (trackers.source(profile, KEY) != "own") return
        trackers.keep(profile, KEY, null)
        prefs.edit().remove(waitingKey(profile)).apply()
    }

    // ------------------------------------------------------------ asking

    private fun headers(key: String) = mapOf("Accept" to "application/json", "Authorization" to "Bearer $key")

    /** One request after another, 50 ms apart: the site allows 300 in ten seconds. */
    private val line = Mutex()
    private var askedAt = 0L

    /** The answer's body; null for an empty one. Ends when the profile's connection changes meanwhile. */
    private suspend fun ask(profile: String, method: String, path: String, body: JsonObject? = null): JsonElement? {
        val s = session(profile) ?: throw PmdbRefused(401)
        fun still() { if (session(profile) != s) throw PmdbRefused(0) }
        return line.withLock {
            var r = PmdbReply(0)
            for (attempt in 0..TRIES) {
                still()
                val wait = GAP - (now() - askedAt)
                if (wait > 0) sleep(minOf(wait, GAP))
                askedAt = now()
                r = http(method, SITE + path, headers(s.apiKey), body?.toString())
                if (r.status !in BUSY || attempt == TRIES) break
                sleep(r.retryAfter?.let { minOf(it, 60) * 1000L } ?: minOf(1000L shl attempt, 8000L))
            }
            still()
            // Refused: gone here only, so a newer key from another device takes its place.
            if (r.status == 401) trackers.expire(profile, KEY)
            if (!r.ok) throw PmdbRefused(r.status)
            r.json
        }
    }

    // ------------------------------------------------------------ numbers

    /** A title as PublicMetaDB names it; an anime's own numbering is turned into its show's (ids.ts). */
    suspend fun target(id: String, type: String, imdb: String? = null, episode: Pair<Int, Int>? = null): PmdbTarget? {
        val isMovie = type == "movie"
        val kind = listOf("kitsu", "mal", "anilist", "anidb").firstOrNull { id.startsWith("$it:") }
            ?: return listOf(id, imdb.orEmpty()).firstOrNull { it.startsWith("tmdb:") || it.startsWith("tt") }?.let { PmdbTarget.of(it, isMovie, episode) }
        val z = anime(kind, id.split(':')[1]) ?: return PmdbTarget.of(id, isMovie, episode)
        val maps = z["mappings"].obj()
        val tmdb = loose(maps?.get("themoviedb_id"))
        val tt = maps.string("imdb_id")
        val film = isMovie || maps.string("type")?.uppercase() == "MOVIE"
        var t = PmdbTarget(tmdb, film && episode == null, idType = tt?.let { "imdb" }, idValue = tt)
        if (tmdb == null && tt == null) {
            val mal = loose(maps?.get("mal_id")) ?: return PmdbTarget.of(id, isMovie, episode)
            t = t.copy(idType = "mal", idValue = mal.toString())
        }
        if (episode != null) {
            // Which season and episode of the whole show an anime's own episode is.
            val there = z["episodes"].obj()?.get(episode.second.toString()).obj()
            val all = there.int("absoluteEpisodeNumber") ?: 0
            t = if (tmdb != null && all > 0 && (tmdb in LONG || oneSeason(tmdb) == true)) t.copy(season = 1, episode = all)
            else t.copy(season = there.int("seasonNumber") ?: episode.first, episode = there.int("episodeNumber") ?: episode.second)
        }
        return t
    }

    private val animes = java.util.concurrent.ConcurrentHashMap<String, JsonObject>()

    private suspend fun anime(kind: String, n: String): JsonObject? {
        val key = "${kind}_id=$n"
        animes[key]?.let { return it }
        if (n.toLongOrNull() == null) return null
        val z = try { http("GET", "https://api.ani.zip/mappings?$key", mapOf("Accept" to "application/json"), null).takeIf { it.ok }?.json.obj() }
        catch (e: CancellationException) { throw e } catch (e: Exception) { null } ?: return null
        if (animes.size > 100) animes.clear()
        animes[key] = z
        return z
    }

    /** With TMDB's number, which most calls need; PublicMetaDB knows it by the others. What it doesn't know is asked again a day later. */
    internal suspend fun resolved(profile: String, t: PmdbTarget): PmdbTarget? {
        if (t.tmdb != null) return t
        val type = t.idType ?: return null
        val value = t.idValue ?: return null
        val key = "$type:$value"
        fun known() = prefs.getString(NUMBERS, null)?.let { runCatching { Parser.parseToJsonElement(it) }.getOrNull() }.obj() ?: JsonObject(emptyMap())
        var found = known()[key].obj()
        if (found == null || found.long("tmdb") == null && now() - (found.long("at") ?: 0) >= UNKNOWN_MS) {
            val answer = try { numberIn(ask(profile, "GET", "/api/external/mappings/lookup?id_type=${enc(type)}&id_value=${enc(value)}")) }
            catch (e: CancellationException) { throw e }
            catch (e: Exception) { if ((e as? PmdbRefused)?.status == 404) null else return null }
            found = buildJsonObject { put("at", now()); answer?.let { (n, media) -> put("tmdb", n); media?.let { put("media", it) } } }
            val all = known().takeIf { it.size <= 2000 }.orEmpty() + (key to found)
            prefs.edit().putString(NUMBERS, JsonObject(all).toString()).apply()
        }
        val n = found.long("tmdb") ?: return null
        if (found.string("media")?.let { it != t.media } == true) return null
        return t.copy(tmdb = n)
    }

    // ------------------------------------------------------------ watched

    suspend fun mark(profile: String, t: PmdbTarget, watched: Boolean): Boolean {
        if (session(profile) == null) return false
        val known = resolved(profile, t) ?: return false
        return try {
            if (watched) ask(profile, "POST", "/api/external/watched", buildJsonObject {
                put("tmdb_id", known.tmdb); put("media_type", known.media); put("watched_at", isoOf(now()))
                // A film never has a season.
                if (!known.isMovie) { put("season", known.season); put("episode", known.episode) }
                known.idType?.let { put("id_type", it); put("id_value", known.idValue) }
            }) else ask(profile, "DELETE", "/api/external/watched?" + listOfNotNull(
                "media_type=${known.media}", "tmdb_id=${known.tmdb}",
                known.season?.takeUnless { known.isMovie }?.let { "season=$it" }, known.episode?.takeUnless { known.isMovie }?.let { "episode=$it" },
                known.idType?.let { "id_type=${enc(it)}&id_value=${enc(known.idValue.orEmpty())}" },
            ).joinToString("&"))
            true
        } catch (e: CancellationException) { throw e } catch (e: Exception) { failed(if (watched) "watched" else "unwatched", e); false }
    }

    /** A film or show ticked by hand, with the episodes meant. */
    suspend fun mark(profile: String, id: String, type: String, imdb: String?, episodes: List<Pair<Int, Int>>, watched: Boolean) {
        if (session(profile) == null) return
        if (type == "movie") { target(id, type, imdb)?.let { mark(profile, it, watched) }; return }
        for (e in episodes) target(id, type, imdb, e)?.let { mark(profile, it, watched) }
    }

    // ------------------------------------------------------------ places

    /** Everything left part-way, newest first; throws where it couldn't be read. */
    suspend fun places(profile: String): List<PmdbPlace> {
        val out = ArrayList<PmdbPlace>()
        for (page in 1..10) {
            val o = ask(profile, "GET", "/api/external/resume?page=$page&perPage=100").obj()
            val items = o?.get("items").arr() ?: throw PmdbRefused(200)
            items.mapNotNullTo(out) { e ->
                val i = e.obj() ?: return@mapNotNullTo null
                val film = (i.string("media_type") ?: return@mapNotNullTo null) == "movie"
                val s = i.int("season")?.takeIf { it != 0 && !film }
                val ep = i.int("episode")?.takeIf { it != 0 && !film }
                PmdbPlace(
                    idOf(i) ?: return@mapNotNullTo null, PmdbTarget(i.long("tmdb_id") ?: return@mapNotNullTo null, film, s, ep), i.long("position_ms") ?: 0,
                    i.long("runtime_ms")?.takeIf { it > 0L } ?: if (film) 6_300_000L else 2_640_000L, i.string("title"), i.string("poster"),
                    (i.string("updated") ?: i.string("created"))?.let { isoMs(it.replace(' ', 'T')) } ?: 0,
                )
            }
            if (items.isEmpty() || page >= (o.int("totalPages") ?: 1)) break
        }
        return out.sortedByDescending { it.at }
    }

    /** A place taken off Continue Watching. */
    suspend fun dismiss(profile: String, place: String) {
        try { forget(profile, place) } catch (e: CancellationException) { throw e } catch (e: Exception) { failed("dismissal", e) }
    }

    private suspend fun forget(profile: String, id: String) {
        try { ask(profile, "DELETE", "/api/external/resume/${enc(id)}") } catch (e: PmdbRefused) { if (e.status != 404) throw e }
    }

    private suspend fun forget(profile: String, target: PmdbTarget) {
        val t = resolved(profile, target) ?: return
        try {
            for (page in 1..3) {
                val o = ask(profile, "GET", "/api/external/resume?page=$page&perPage=100").obj()
                val items = o?.get("items").arr()?.takeIf { it.isNotEmpty() } ?: return
                val at = items.mapNotNull { it.obj() }.firstOrNull { i ->
                    i.long("tmdb_id") == t.tmdb && i.string("media_type") == t.media &&
                        (i.int("season") ?: 0) == (if (t.isMovie) 0 else t.season ?: 0) && (i.int("episode") ?: 0) == (if (t.isMovie) 0 else t.episode ?: 0)
                }
                if (at != null) { idOf(at)?.let { forget(profile, it) }; return }
                if (page >= (o.int("totalPages") ?: 1)) return
            }
        } catch (e: CancellationException) { throw e } catch (e: Exception) { failed("clearing a place", e) }
    }

    /** How far a playback is, kept here first so that nothing is lost when it can't be sent; at its end, watched. */
    suspend fun left(profile: String, t: PmdbTarget, pos: Long, dur: Long, watched: Boolean) {
        if (dur <= 0 || session(profile) == null) return
        val w = Waiting(t, pos, dur, watched, now())
        wait(profile, w)
        if (tell(profile, w)) wait(profile, null, but = w)
    }

    private suspend fun tell(profile: String, w: Waiting): Boolean {
        val t = w.target
        if (w.watched) {
            if (!mark(profile, t, watched = true)) return false
            forget(profile, t)
            return true
        }
        for (again in listOf(false, true)) try {
            val answer = ask(profile, "POST", "/api/external/resume", buildJsonObject {
                put("media_type", t.media); put("season", if (t.isMovie) 0 else t.season ?: 0); put("episode", if (t.isMovie) 0 else t.episode ?: 0)
                put("position_ms", w.pos); put("runtime_ms", w.dur)
                t.tmdb?.let { put("tmdb_id", it) }
                t.idType?.let { put("id_type", it); put("id_value", t.idValue) }
            }).obj()
            if (answer.string("action") == "completed") { mark(profile, t, watched = true); forget(profile, t) }
            return true
        } catch (e: CancellationException) { throw e } catch (e: Exception) {
            // It holds another place for the same thing.
            if ((e as? PmdbRefused)?.status == 409 && !again) forget(profile, t) else { failed("place", e); return false }
        }
        return false
    }

    @Serializable
    internal data class Waiting(val target: PmdbTarget, val pos: Long, val dur: Long, val watched: Boolean, val at: Long)

    internal fun waiting(profile: String): List<Waiting> =
        prefs.getString(waitingKey(profile), null)?.let { runCatching { Parser.decodeFromString<List<Waiting>>(it) }.getOrNull() }.orEmpty()

    /** Newest first, one for each thing; `but` takes away just that one, so a newer place put there meanwhile stays. */
    @Synchronized private fun wait(profile: String, w: Waiting?, but: Waiting? = null) {
        val all = listOfNotNull(w) + waiting(profile).filter { it != but && it.target != w?.target }
        val e = prefs.edit()
        if (all.isEmpty()) e.remove(waitingKey(profile)) else e.putString(waitingKey(profile), Parser.encodeToString(all.take(MOST_WAITING)))
        e.apply()
    }

    /** Sends what couldn't be sent before; what is a week old is let go. */
    suspend fun catchUp(profile: String) {
        for (w in waiting(profile).reversed()) {
            if (now() - w.at < WAITING_MS && !tell(profile, w)) return
            wait(profile, null, but = w)
        }
    }

    private fun failed(what: String, e: Exception) {
        android.util.Log.w("HarborTV", "PublicMetaDB $what failed: ${(e as? PmdbRefused)?.status ?: e.javaClass.simpleName}")
    }

    companion object {
        /** The other apps' key, under which the vault carries it. */
        const val KEY = "harbor.publicmetadb.session.v1"
        const val SITE = "https://publicmetadb.com"
        private const val NUMBERS = "pmdb.numbers"
        private const val GAP = 50L
        private const val TRIES = 3
        private const val WAITING_MS = 7 * 86_400_000L
        private const val MOST_WAITING = 20
        private const val UNKNOWN_MS = 86_400_000L
        private val BUSY = setOf(429, 500, 502, 503)

        /** Shows TMDB has in one long season, where other sites count several. */
        private val LONG = setOf<Long>(65942, 37854, 46260, 31910, 30984, 73223, 12971, 12609, 46298, 57243, 46261, 2362, 70881, 1434, 46262, 1433, 45790, 60572, 67075)

        private fun waitingKey(profile: String) = "pmdb.waiting.$profile"
        private fun enc(s: String) = java.net.URLEncoder.encode(s, "UTF-8").replace("+", "%20")
        private fun idOf(o: JsonObject): String? = o.string("id") ?: o.long("id")?.toString()
        private fun loose(v: JsonElement?): Long? = (v as? JsonPrimitive)?.content?.toLongOrNull()

        /** The TMDB number wherever it stands in an answer. */
        internal fun numberIn(j: JsonElement?, depth: Int = 0): Pair<Long, String?>? {
            if (j == null || j is JsonNull || depth > 4) return null
            if (j is JsonArray) return j.firstNotNullOfOrNull { numberIn(it, depth + 1) }
            val o = j.obj() ?: return null
            for ((k, v) in o) if (k.lowercase() == "tmdb_id" || k.lowercase() == "themoviedb_id") {
                val n = loose(v)?.takeIf { it > 0 } ?: continue
                return n to (o.string("media_type") ?: o.string("mediaType"))?.lowercase()?.takeIf { it == "movie" || it == "tv" }
            }
            return o.values.firstNotNullOfOrNull { numberIn(it, depth + 1) }
        }

        private suspend fun overHttp(method: String, url: String, headers: Map<String, String>, body: String?): PmdbReply = withContext(Dispatchers.IO) {
            val b = Request.Builder().url(url)
            headers.forEach { (k, v) -> b.header(k, v) }
            Net.client.newCall(b.method(method, body?.toRequestBody("application/json".toMediaType())).build()).execute().use {
                PmdbReply(it.code, it.body?.string().orEmpty(), it.header("Retry-After")?.trim()?.toIntOrNull())
            }
        }
    }
}

/** When a playback's place is worth telling PublicMetaDB: when it stops, after a jump, and once a minute (scrobble-hook.ts). */
class PlaceKeeper(private val point: Double?, private val tell: (pos: Long, dur: Long, watched: Boolean) -> Unit) {
    private var savedAt = 0L
    private var saved = -10_000L
    private var seen: Pair<Long, Long>? = null
    private var done = false

    fun playing(pos: Long, dur: Long, now: Long = System.currentTimeMillis()) {
        val before = seen
        seen = pos to now
        if (before != null) {
            val moved = kotlin.math.abs(pos - before.first)
            val took = maxOf(now - before.second, 1)
            if (moved > 4000 && (took < 1500 || moved.toDouble() / took > 2.5)) return save(pos, dur, now)
        }
        if (now - savedAt >= 60_000 && kotlin.math.abs(pos - saved) >= 10_000) save(pos, dur, now)
    }

    fun paused(pos: Long, dur: Long, now: Long = System.currentTimeMillis()) {
        if (seen == null) return
        seen = null
        save(pos, dur, now)
    }

    /** The video ended, or the player was left. */
    fun finished(pos: Long, dur: Long, now: Long = System.currentTimeMillis()) = save(pos, dur, now)

    private fun save(pos: Long, dur: Long, now: Long) {
        if (dur < 120_000 || done) return
        val part = pos.coerceIn(0, dur).toDouble() / dur
        if (part < 0.02) return
        done = part >= (point ?: 0.9)
        savedAt = now
        saved = pos
        tell(minOf(pos, dur), dur, done)
    }
}
