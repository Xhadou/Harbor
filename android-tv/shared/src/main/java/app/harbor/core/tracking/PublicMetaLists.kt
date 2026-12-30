package app.harbor.core.tracking

import android.content.SharedPreferences
import app.harbor.core.base.readJson
import app.harbor.core.base.trKey
import app.harbor.core.streams.array
import app.harbor.core.streams.at
import app.harbor.core.streams.bool
import app.harbor.core.streams.content
import app.harbor.core.streams.looseDouble
import app.harbor.core.streams.looseInt
import app.harbor.core.streams.obj
import app.harbor.tv.Meta
import app.harbor.tv.Net
import app.harbor.tv.PmdbTarget
import app.harbor.tv.PublicMetaDb
import app.harbor.tv.Trackers
import app.harbor.tv.isoMs
import java.net.URLEncoder
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody

// PublicMetaDB's lists, what it has as watched and dropping a show (PublicMetaDb.swift). The connection, marks and
// places are app.harbor.tv.PublicMetaDb's. The key is never logged.

/** An answer to a list call. */
class PmdbListReply(val status: Int, val body: String = "", val retryAfter: Int? = null)

private suspend fun listsOverHttp(method: String, url: String, headers: Map<String, String>, body: String?): PmdbListReply = withContext(Dispatchers.IO) {
    val b = Request.Builder().url(url)
    headers.forEach { (k, v) -> b.header(k, v) }
    Net.client.newCall(b.method(method, body?.toRequestBody("application/json".toMediaType())).build()).execute().use {
        PmdbListReply(it.code, it.body?.string().orEmpty(), it.header("Retry-After")?.trim()?.toIntOrNull())
    }
}

data class PmdbList(val id: String, val name: String, val isWatchlist: Boolean, val count: Int)

data class PmdbListItem(
    val id: String,
    val tmdb: Long,
    val isMovie: Boolean,
    val title: String? = null,
    val poster: String? = null,
    val year: Int? = null,
    val added: Long? = null,
) {
    val meta: Meta
        get() = Meta(
            id = "tmdb:${if (isMovie) "movie" else "tv"}:$tmdb", type = if (isMovie) "movie" else "series",
            name = title ?: "${if (isMovie) "Movie" else "Series"} ($tmdb)", poster = poster, releaseInfo = year?.toString(),
        )

    internal companion object {
        fun of(o: JsonObject): PmdbListItem? {
            val id = o["id"].content ?: return null
            val n = o["tmdb_id"].looseDouble?.toLong() ?: return null
            val media = o["media_type"].content
            if (media != "movie" && media != "tv") return null
            // A whole address, TMDB's path, or nothing.
            val p = o["poster"].content?.trim() ?: ""
            val poster = when {
                p.startsWith("http://") || p.startsWith("https://") -> p
                p.startsWith("/") && p.length > 1 -> "https://image.tmdb.org/t/p/w500$p"
                else -> null
            }
            return PmdbListItem(id, n, media == "movie", o["title"].content, poster, o["year"].looseInt, o["created"].content?.let { isoMs(it.replace(' ', 'T')) }?.takeIf { it > 0 })
        }
    }
}

/** Where a title stands on the list "Add to PMDB" goes to. */
data class PmdbStanding(
    val target: PmdbTarget,
    /** The list's own name; null when the first press is what makes it. */
    val list: String?,
    val on: Boolean,
)

sealed class PmdbFailure(
    /** The released app's words (PmdbListError). */
    val words: String,
) : Exception(words) {
    object signedOut : PmdbFailure(trKey("Couldn't load PublicMetaDB lists. Try refreshing."))
    object read : PmdbFailure(trKey("Couldn't load PublicMetaDB lists. Try refreshing."))
    object missing : PmdbFailure(trKey("This PublicMetaDB list is unavailable. Choose another list in Library."))
    object create : PmdbFailure(trKey("Couldn't create your PublicMetaDB watchlist. Try again."))
    object add : PmdbFailure(trKey("Couldn't add this title to the PublicMetaDB list. Try again."))
    object remove : PmdbFailure(trKey("Couldn't remove this title from the PublicMetaDB list. Try again."))
}

class PublicMetaLists(
    private val db: PublicMetaDb,
    private val trackers: Trackers,
    private val store: SharedPreferences,
    private val http: suspend (method: String, url: String, headers: Map<String, String>, body: String?) -> PmdbListReply = ::listsOverHttp,
    private val now: () -> Long = System::currentTimeMillis,
    private val sleep: suspend (Long) -> Unit = { delay(it) },
) {
    private val line = Mutex()
    private var askedAt = 0L
    @Volatile private var held: Pair<PublicMetaDb.Session, List<PmdbList>>? = null

    fun rename(profile: String, username: String) {
        val s = db.session(profile) ?: return
        if (trackers.source(profile, PublicMetaDb.KEY) != "own") return
        val next = PublicMetaDb.Session(s.apiKey, username.trim().ifEmpty { null }, s.validatedAt)
        trackers.connectOwn(profile, PublicMetaDb.KEY, next.stored)
    }

    // Asking

    /** The answer's body; null for an empty one. Ends when the profile's connection changes meanwhile. */
    private suspend fun ask(profile: String, method: String, path: String, body: JsonObject? = null): JsonElement? {
        val s = db.session(profile) ?: throw PmdbFailure.signedOut
        fun still() { if (db.session(profile) != s) throw Refused(0) }
        val headers = mapOf("Accept" to "application/json", "Authorization" to "Bearer ${s.apiKey}")
        return line.withLock {
            var r = PmdbListReply(0)
            for (attempt in 0..TRIES) {
                still()
                val wait = GAP - (now() - askedAt)
                if (wait > 0) sleep(minOf(wait, GAP))
                askedAt = now()
                r = http(method, PublicMetaDb.SITE + path, headers, body?.toString())
                if (r.status !in BUSY || attempt == TRIES) break
                sleep(r.retryAfter?.let { minOf(it, 60) * 1000L } ?: minOf(1000L shl attempt, 8000L))
            }
            still()
            // Refused: gone here only, so a newer key from another device takes its place.
            if (r.status == 401) trackers.expire(profile, PublicMetaDb.KEY)
            if (r.status !in 200..299) throw Refused(r.status)
            r.body.takeIf { it.isNotBlank() }?.let { try { readJson(it) } catch (e: CancellationException) { throw e } catch (_: Exception) { null } }
        }
    }

    /** Every page of a list; one that breaks off is worse than none. */
    private suspend fun pages(profile: String, path: String): List<JsonObject> {
        val out = mutableListOf<JsonObject>()
        val seen = mutableSetOf<String>()
        for (page in 1..100) {
            val o = ask(profile, "GET", "$path?page=$page&perPage=100").obj
            val items = o?.get("items").array ?: throw PmdbFailure.read
            for (item in items) {
                val i = item.obj
                val id = i?.get("id").content
                if (i == null || id == null || !seen.add(id)) throw PmdbFailure.read
                out += i
            }
            val total = o?.get("total").looseInt
            val all = o?.get("totalPages").looseInt
            if (total != null && out.size >= total) return out
            if (items.isEmpty() || (all != null && page >= all)) {
                if (total != null && out.size < total) throw PmdbFailure.read
                return out
            }
            if (total == null && all == null && items.size < 100) return out
        }
        throw PmdbFailure.read
    }

    // Lists

    /** The list "Add to PMDB" goes to; null is the watchlist. */
    fun usual(profile: String): String? = store.getString(listKey(profile), null)

    fun setUsual(profile: String, list: String?) {
        if (list != null) store.edit().putString(listKey(profile), list).apply() else store.edit().remove(listKey(profile)).apply()
    }

    suspend fun lists(profile: String, anew: Boolean = false): List<PmdbList> {
        val s = db.session(profile) ?: throw PmdbFailure.signedOut
        if (!anew) held?.let { if (it.first == s) return it.second }
        try {
            val found = pages(profile, "/api/external/lists").map { o ->
                val type = o["type"].content
                if (type != "watchlist" && type != "custom") throw PmdbFailure.read
                PmdbList(o["id"].content!!, o["name"].content ?: "", type == "watchlist", o["item_count"].looseInt ?: 0)
            }
            held = s to found
            return found
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            throw PmdbFailure.read
        }
    }

    suspend fun items(profile: String, of: String): List<PmdbListItem> = try {
        pages(profile, "/api/external/lists/${encoded(of)}/items").map { o ->
            val i = PmdbListItem.of(o)
            val there = o["list_id"].content
            if (i == null || (there != null && there != of)) throw PmdbFailure.read
            i
        }
    } catch (e: CancellationException) {
        throw e
    } catch (e: Refused) {
        throw if (e.status == 404) PmdbFailure.missing else PmdbFailure.read
    } catch (e: Exception) {
        throw PmdbFailure.read
    }

    /** The list by its id, or the watchlist, which there may not be yet. */
    private suspend fun list(profile: String, id: String?, anew: Boolean = false): PmdbList? {
        val all = lists(profile, anew)
        if (id == null) return all.firstOrNull { it.isWatchlist }
        return all.firstOrNull { it.id == id } ?: throw PmdbFailure.missing
    }

    private suspend fun made(profile: String): PmdbList {
        list(profile, null, anew = true)?.let { return it }
        try {
            val body = buildJsonObject { put("name", "Watchlist"); put("type", "watchlist"); put("is_public", false) }
            val o = ask(profile, "POST", "/api/external/lists", body).at("item").obj
            val id = o?.get("id").content
            if (id == null || o?.get("type").content != "watchlist") throw PmdbFailure.create
            held = null
            return PmdbList(id, o?.get("name").content ?: "Watchlist", true, 0)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            // Its site or another device was first.
            if ((e as? Refused)?.status == 409) list(profile, null, anew = true)?.let { return it }
            throw PmdbFailure.create
        }
    }

    suspend fun put(profile: String, target: PmdbTarget, on: Boolean, list: String? = null) {
        val failed = if (on) PmdbFailure.add else PmdbFailure.remove
        val n = target.tmdb ?: throw failed
        val to = list(profile, list)
        if (to == null) {
            if (!on) return
            made(profile)
            return put(profile, target, true, null)
        }
        val path = "/api/external/lists/${encoded(to.id)}/items"
        try {
            val answer = if (on) {
                ask(profile, "POST", path, buildJsonObject { put("tmdb_id", n); put("media_type", if (target.isMovie) "movie" else "tv") })
            } else {
                val i = items(profile, to.id).firstOrNull { it.tmdb == n && it.isMovie == target.isMovie } ?: return
                ask(profile, "DELETE", "$path/${encoded(i.id)}")
            }
            if (answer.at("success").bool == false) throw failed
            held = null
        } catch (e: CancellationException) {
            throw e
        } catch (e: PmdbFailure) {
            throw e
        } catch (e: Refused) {
            throw if (e.status == 404) PmdbFailure.missing else failed
        } catch (e: Exception) {
            throw failed
        }
    }

    /** Whether a title is on the list "Add to PMDB" goes to; null without a connection, or for a title PublicMetaDB doesn't know. */
    suspend fun standing(profile: String, m: Meta): PmdbStanding? {
        if (db.session(profile) == null) return null
        val t = db.target(m.id, m.type, m.imdb_id) ?: return null
        val known = db.resolved(profile, t) ?: return null
        val n = known.tmdb ?: return null
        val l = list(profile, usual(profile))
        val on = l != null && items(profile, l.id).any { it.tmdb == n && it.isMovie == known.isMovie }
        return PmdbStanding(known, l?.name?.ifBlank { null }, on)
    }

    suspend fun toggle(profile: String, s: PmdbStanding): PmdbStanding {
        put(profile, s.target, !s.on, usual(profile))
        return s.copy(on = !s.on)
    }

    // Watched and dropped

    /**
     * What of a title PublicMetaDB has as watched, in the title's own numbering: the film, or which of `episodes`
     * (season to episode). Null when it couldn't be read.
     */
    suspend fun seen(profile: String, m: Meta, episodes: List<Pair<Int, Int>>): Pair<Boolean, Set<Pair<Int, Int>>>? {
        if (db.session(profile) == null) return null
        val raw = db.target(m.id, m.type, m.imdb_id) ?: return null
        val t = db.resolved(profile, raw) ?: return null
        val n = t.tmdb ?: return null
        val media = if (t.isMovie) "movie" else "tv"
        val q = listOfNotNull(
            "media_type=$media", "tmdb_id=$n",
            t.season?.takeUnless { t.isMovie }?.let { "season=$it" }, t.episode?.takeUnless { t.isMovie }?.let { "episode=$it" },
            t.idType?.let { "id_type=${encoded(it)}&id_value=${encoded(t.idValue.orEmpty())}" },
        ).joinToString("&")
        var film = false
        val there = mutableSetOf<Pair<Int, Int>>()
        try {
            for (page in 1..25) {
                val o = ask(profile, "GET", "/api/external/watched?page=$page&perPage=100&$q").obj
                val items = o?.get("items").array ?: return null
                // The site need not keep to the title asked for.
                for (i in items.mapNotNull { it.obj }) {
                    if (i["tmdb_id"].looseDouble?.toLong() != n || i["media_type"].content != media) continue
                    if (t.isMovie) { film = true; continue }
                    val s = i["season"].looseInt ?: continue
                    val e = i["episode"].looseInt ?: continue
                    there += s to e
                }
                if (items.isEmpty() || page >= (o?.get("totalPages").looseInt ?: 1)) break
            }
        } catch (e: Exception) {
            currentCoroutineContext().ensureActive()
            return null
        }
        if (t.isMovie || !Regex("(kitsu|mal|anilist|anidb):.*").matches(m.id)) return film to there.intersect(episodes.toSet())
        val own = mutableSetOf<Pair<Int, Int>>()
        for (e in episodes) {
            val x = db.target(m.id, m.type, m.imdb_id, e) ?: continue
            if ((x.season ?: continue) to (x.episode ?: continue) in there) own += e
        }
        return film to own
    }

    /** Marks a show dropped, takes it off the list and forgets where it was left. */
    suspend fun drop(profile: String, m: Meta): Boolean {
        if (m.type == "movie") return false
        val raw = db.target(m.id, m.type, m.imdb_id) ?: return false
        val t = db.resolved(profile, raw) ?: return false
        val n = t.tmdb ?: return false
        return try {
            val body = buildJsonObject { put("tmdb_id", n); put("media_type", "tv") }
            if (ask(profile, "POST", "/api/external/dropped", body).at("success").bool == false) return false
            put(profile, t, false, usual(profile))
            for (p in db.places(profile)) if (p.target.tmdb == n && !p.target.isMovie) db.dismiss(profile, p.id)
            true
        } catch (e: Exception) {
            currentCoroutineContext().ensureActive()
            false
        }
    }

    private companion object {
        const val GAP = 50L
        const val TRIES = 3
        val BUSY = setOf(429, 500, 502, 503)

        fun listKey(profile: String) = "pmdb.list.$profile"
        fun encoded(s: String): String = URLEncoder.encode(s, "UTF-8").replace("+", "%20")
    }
}
