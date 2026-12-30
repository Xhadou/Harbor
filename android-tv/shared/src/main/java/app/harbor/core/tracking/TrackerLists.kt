package app.harbor.core.tracking

import android.content.SharedPreferences
import app.harbor.core.base.trKey
import app.harbor.core.home.quietly
import app.harbor.core.streams.array
import app.harbor.core.streams.bool
import app.harbor.core.streams.content
import app.harbor.core.streams.double
import app.harbor.core.streams.looseInt
import app.harbor.core.streams.obj
import app.harbor.core.streams.text
import app.harbor.tv.Anime
import app.harbor.core.titles.HttpReply
import app.harbor.core.titles.TrackedIds
import app.harbor.core.titles.TraktSend
import app.harbor.tv.Meta
import app.harbor.tv.Parser
import app.harbor.tv.Tracker
import app.harbor.tv.isoMs
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonObject
import java.util.Locale

// A profile's lists on Trakt, Simkl, MyAnimeList and AniList, as My Library shows and changes them (TrackerLists.swift).

/** How far the viewer is with a title, in the words the four services share. */
enum class TrackedStatus(val label: String, val aniList: String, val mal: String?, val simkl: String?) {
    Watching(trKey("Watching"), "CURRENT", "watching", "watching"),
    Planned(trKey("Plan to Watch"), "PLANNING", "plan_to_watch", "plantowatch"),
    Completed(trKey("Completed"), "COMPLETED", "completed", "completed"),
    /** MyAnimeList marks a rewatch apart from the status. */
    Rewatching(trKey("Rewatching"), "REPEATING", null, null),
    Paused(trKey("On Hold"), "PAUSED", "on_hold", "hold"),
    Dropped(trKey("Dropped"), "DROPPED", "dropped", "dropped");

    /** A rewatch stands with what is being watched. */
    val section: TrackedStatus get() = if (this == Rewatching) Watching else this

    companion object {
        /** What a title can be set to there. */
        fun choices(t: Tracker): List<TrackedStatus> = if (t == Tracker.Mal) entries.filter { it.mal != null } else entries.toList()

        /** The page's sections. */
        val sections = listOf(Watching, Planned, Completed, Paused, Dropped)
    }
}

/** A title on one of the lists. */
data class TrackedTitle(
    val meta: Meta,
    /** When it was put there or watched, where the service says. */
    val date: Long? = null,
    val status: TrackedStatus? = null,
    /** Every status its seasons have, for an anime listed season by season. */
    val statuses: Set<TrackedStatus> = emptySet(),
    val progress: Int = 0,
    val total: Int? = null,
    /** The service's number for the anime, and AniList's for the entry. */
    val media: Int = 0,
    val entry: Int = 0,
    val isPrivate: Boolean = false,
) {
    val id: String get() = meta.id
    val isMovie: Boolean get() = meta.type == "movie"
}

/** An anime list's section: a status, or a list of the viewer's own by its name. */
data class TrackedList(val status: TrackedStatus?, val name: String, val items: List<TrackedTitle>) {
    val id: String get() = status?.name?.lowercase() ?: "own:$name"
}

data class SimklLists(val movies: List<TrackedTitle> = emptyList(), val shows: List<TrackedTitle> = emptyList(), val anime: List<TrackedTitle> = emptyList())

data class TraktLists(val watchlist: List<TrackedTitle>, val history: List<TrackedTitle>)

class TrackerLists(
    internal val calls: TrackerCalls,
    internal val profile: String,
    /** Where Simkl's list is kept between visits: it asks to be told what changed, not for everything. */
    private val store: SharedPreferences,
    /** An anime's name in the language the viewer chose, of its English, Romaji and native ones. */
    private val naming: (english: String?, romaji: String?, native: String?) -> String? = { e, r, n ->
        listOf(e, r, n).firstOrNull { !it.isNullOrBlank() }
    },
) {
    fun connected(t: Tracker): Boolean = calls.session(profile, t) != null

    internal suspend fun ask(t: Tracker, method: String, path: String, json: JsonElement? = null, form: List<Pair<String, String>>? = null) =
        calls.ask(profile, t, method, path, json, form)

    // ------------------------------------------------------------ Trakt

    /** The watchlist, newest first, and the last 200 of the history, each title once. */
    suspend fun trakt(): TraktLists = coroutineScope {
        val saved = async { traktWatchlist() }
        val seen = ask(Tracker.Trakt, "GET", "/sync/history?limit=200").array.orEmpty()
        val history = seen.mapNotNull { traktTitle(it, it.path("type").content == "movie", "watched_at") }.distinctBy { it.id }
        TraktLists(saved.await(), history)
    }

    suspend fun traktWatchlist(): List<TrackedTitle> =
        ask(Tracker.Trakt, "GET", "/sync/watchlist?sort_by=added&sort_how=desc").array.orEmpty().mapNotNull { r ->
            val kind = r.path("type").content
            if (kind != "movie" && kind != "show") null else traktTitle(r, kind == "movie", "listed_at")
        }

    private fun traktTitle(r: JsonElement, movie: Boolean, date: String): TrackedTitle? {
        val t = r.path(if (movie) "movie" else "show").obj ?: return null
        val name = t["title"].content ?: return null
        val imdb = t["ids"].path("imdb").content
        val id = imdb ?: t["ids"].path("tmdb").looseInt?.let { "tmdb:${if (movie) "movie" else "tv"}:$it" } ?: return null
        val meta = Meta(id = id, type = if (movie) "movie" else "series", name = name, poster = poster(imdb), releaseInfo = t["year"].text, imdb_id = imdb)
        return TrackedTitle(meta, date = r.path(date).content?.let(::isoMs)?.takeIf { it > 0 })
    }

    /** Sends what of the library can go to Trakt; how many it has of them now. */
    suspend fun export(plan: WatchlistMove): Int {
        var sent = 0
        var first: Exception? = null
        for ((kind, list) in listOf("movies" to plan.films, "shows" to plan.shows)) for (part in list.chunked(100)) {
            try {
                val body = buildJsonObject { put(kind, JsonArray(part.map { ids -> buildJsonObject { put("ids", ids) } })) }
                val r = ask(Tracker.Trakt, "POST", "/sync/watchlist", body)
                for (p in listOf("added", "existing")) for (k in listOf("movies", "shows")) sent += r.path(p, k).looseInt ?: 0
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                first = first ?: e
            }
        }
        if (sent == 0) first?.let { throw it }
        return sent
    }

    // ------------------------------------------------------------ saving

    /**
     * Puts a title on Trakt's watchlist or Simkl's plan to watch, or takes it off. One that Simkl has further
     * along stays as it is there: taking it off would forget what was watched of it.
     */
    suspend fun save(ids: TrackedIds, t: Tracker, on: Boolean) {
        if (!connected(t)) return
        val there = (if (t == Tracker.Trakt) ids.trakt else if (t == Tracker.Simkl) ids.simkl else null) ?: return
        val one = JsonArray(listOf(buildJsonObject { put("ids", there) }))
        val bucket = if (ids.isMovie) "movies" else "shows"
        try {
            if (t == Tracker.Trakt) {
                ask(t, "POST", if (on) "/sync/watchlist" else "/sync/watchlist/remove", buildJsonObject { put(bucket, one) })
                return
            }
            val status = simklItems().status(ids)
            if (on && status == null) ask(t, "POST", "/sync/add-to-list", buildJsonObject {
                put("to", "plantowatch")
                put(bucket, JsonArray(listOf(buildJsonObject { put("to", "plantowatch"); put("ids", there) })))
            }) else if (!on && status == TrackedStatus.Planned) ask(t, "POST", "/sync/history/remove", buildJsonObject { put(bucket, one) })
        } catch (e: CancellationException) {
            throw e
        } catch (_: Exception) {
        }
    }

    // ------------------------------------------------------------ Simkl

    /** What Simkl's list held when last read, for the page to open with. */
    fun simklKept(): SimklLists? = simklCache()?.lists(related)

    /** Asks what changed, and only for that. */
    suspend fun simkl(): SimklLists = simklItems().lists(related)

    /**
     * The anime once more, with the sequels and films joined that go by another name but that Simkl
     * says belong together. Null where nothing changes.
     */
    suspend fun simklJoined(): List<TrackedTitle>? {
        val cache = simklCache() ?: return null
        val before = related.toMap()
        val groups = cache.groups()
        if (groups.size <= 1) return null
        for (some in groups.take(50).mapNotNull { it.firstOrNull() }.filter { it.first !in before }.chunked(10)) {
            coroutineScope {
                some.map { (id, item) ->
                    async { related[id] = SimklCache.related(quietly { ask(Tracker.Simkl, "GET", "/${if (item.isMovie) "movies" else "anime"}/$id") }) }
                }.awaitAll()
            }
        }
        val joined = cache.lists(related).anime
        return joined.takeIf { it != cache.lists(before).anime }
    }

    internal suspend fun simklItems(): SimklCache {
        val activities = ask(Tracker.Simkl, "GET", "/sync/activities").obj ?: throw Unreachable()
        var cache = simklCache()
        val marker = activities["all"].content
        if (cache != null && marker != null && cache.synced == marker) return cache
        if (cache != null && cache.synced.isNotEmpty()) {
            val since = java.net.URLEncoder.encode(cache.synced, "UTF-8")
            val last = isoMs(cache.synced)
            cache = cache.take(ask(Tracker.Simkl, "GET", "/sync/all-items/?date_from=$since&extended=full"))
            val removed = listOf("movies", "shows", "tv_shows", "anime").any { k ->
                activities[k].path("removed_from_list").content?.let { isoMs(it) > last } == true
            }
            if (removed) cache = cache.keepOnly(ask(Tracker.Simkl, "GET", "/sync/all-items/?extended=simkl_ids_only"))
        } else {
            var c = SimklCache()
            for (kind in listOf("shows", "movies", "anime")) c = c.take(ask(Tracker.Simkl, "GET", "/sync/all-items/$kind/?extended=full"))
            cache = c
        }
        val done = cache.copy(synced = marker.orEmpty())
        simklKey()?.let { store.edit().putString(it, Parser.encodeToString(done)).apply() }
        return done
    }

    private fun simklKey(): String? = calls.session(profile, Tracker.Simkl)?.let { "simkl.$profile.${it.username.orEmpty()}" }

    private fun simklCache(): SimklCache? =
        simklKey()?.let { store.getString(it, null) }?.let { runCatching { Parser.decodeFromString<SimklCache>(it) }.getOrNull() }

    // ------------------------------------------------------------ MyAnimeList and AniList

    suspend fun anime(t: Tracker): List<TrackedList> = if (t == Tracker.Mal) mal() else aniList()

    private suspend fun mal(): List<TrackedList> {
        var next: String? = "/users/@me/animelist?fields=my_list_status,num_episodes,mean,main_picture,alternative_titles,media_type&nsfw=true&limit=1000"
        val found = ArrayList<TrackedTitle>()
        val seen = HashSet<Int>()
        while (next != null) {
            val page = ask(Tracker.Mal, "GET", next) ?: break
            for (e in page.path("data").array.orEmpty()) {
                val n = e.path("node").obj ?: continue
                val id = n["id"].looseInt ?: continue
                val other = n["alternative_titles"]
                val name = naming(other.path("en").content, n["title"].content, other.path("ja").content) ?: continue
                val s = n["my_list_status"].obj ?: continue
                if (!seen.add(id)) continue
                val status = TrackedStatus.entries.firstOrNull { it.mal != null && it.mal == s["status"].content } ?: continue
                val art = n["main_picture"]
                found += TrackedTitle(
                    Meta(
                        id = "mal:$id", type = if (n["media_type"].content == "movie") "movie" else "series", name = name,
                        poster = art.path("large").content ?: art.path("medium").content, imdbRating = n["mean"].double?.let(::oneDecimal),
                    ),
                    date = s["updated_at"].content?.let(::offsetMs), status = status,
                    progress = s["num_episodes_watched"].looseInt ?: 0, total = n["num_episodes"].looseInt?.takeIf { it > 0 }, media = id,
                )
            }
            // Only ever MyAnimeList's own next page: the sign-in goes with it.
            next = page.path("paging", "next").content?.takeIf { it.startsWith("${TrackerCalls.MAL}/") }?.removePrefix(TrackerCalls.MAL)
        }
        return sections(found)
    }

    private suspend fun aniList(): List<TrackedList> {
        val user = calls.session(profile, Tracker.AniList)?.userId ?: throw Refused(401)
        val body = buildJsonObject { put("query", COLLECTION); putJsonObject("variables") { put("userId", user) } }
        val answer = ask(Tracker.AniList, "POST", "", body)
        val mine = ArrayList<TrackedTitle>()
        val own = ArrayList<TrackedList>()
        val seen = HashSet<Int>()
        for (list in answer.path("data", "MediaListCollection", "lists").array.orEmpty()) {
            val entries = list.path("entries").array.orEmpty().mapNotNull(::aniListTitle)
            if (list.path("isCustomList").bool == true) {
                val name = list.path("name").content?.trim()
                if (name != null && entries.isNotEmpty()) own += TrackedList(null, name, entries)
            } else {
                // The completed ones come split by format, some of them twice.
                mine += entries.filter { seen.add(it.media) }
            }
        }
        return sections(mine) + own
    }

    private fun aniListTitle(e: JsonElement): TrackedTitle? {
        val m = e.path("media").obj ?: return null
        val id = m["id"].looseInt ?: return null
        val entry = e.path("id").looseInt ?: return null
        val status = TrackedStatus.entries.firstOrNull { it.aniList == e.path("status").content } ?: return null
        val t = m["title"]
        val art = m["coverImage"]
        val name = naming(t.path("english").content, t.path("romaji").content, t.path("native").content) ?: return null
        val meta = Meta(
            id = m["idMal"].looseInt?.let { "mal:$it" } ?: "anilist:$id", type = if (m["format"].content == "MOVIE") "movie" else "series", name = name,
            poster = art.path("extraLarge").content ?: art.path("large").content, background = m["bannerImage"].content,
            releaseInfo = m["seasonYear"].text, imdbRating = m["averageScore"].double?.let { oneDecimal(it / 10) },
        )
        return TrackedTitle(
            meta, status = status, progress = e.path("progress").looseInt ?: 0, total = m["episodes"].looseInt, media = id, entry = entry,
            isPrivate = e.path("private").bool == true,
        )
    }

    /** Changes an entry and returns it as the service then has it. Completing one puts it at its last episode. */
    suspend fun set(x: TrackedTitle, t: Tracker, status: TrackedStatus? = null, progress: Int? = null, isPrivate: Boolean? = null): TrackedTitle {
        val at = progress ?: if (status == TrackedStatus.Completed) x.total else null
        if (t == Tracker.Mal) {
            val form = listOfNotNull(status?.mal?.let { "status" to it }, at?.let { "num_watched_episodes" to "$it" })
            val saved = ask(Tracker.Mal, "PATCH", "/anime/${x.media}/my_list_status", form = form)
            return x.copy(
                status = TrackedStatus.entries.firstOrNull { it.mal != null && it.mal == saved.path("status").content } ?: status ?: x.status,
                progress = saved.path("num_episodes_watched").looseInt ?: at ?: x.progress,
            )
        }
        val body = buildJsonObject {
            put("query", SAVE_ENTRY)
            putJsonObject("variables") {
                put("mediaId", x.media)
                status?.let { put("status", it.aniList) }
                at?.let { put("progress", it) }
                isPrivate?.let { put("private", it) }
            }
        }
        val saved = ask(Tracker.AniList, "POST", "", body).path("data", "SaveMediaListEntry").obj ?: throw Unreachable()
        return x.copy(
            status = TrackedStatus.entries.firstOrNull { it.aniList == saved["status"].content } ?: x.status,
            progress = saved["progress"].looseInt ?: x.progress, isPrivate = saved["private"].bool ?: x.isPrivate,
            // Taking it off again asks for the number.
            entry = saved["id"].looseInt ?: x.entry,
        )
    }

    suspend fun remove(x: TrackedTitle, t: Tracker) {
        if (t == Tracker.Mal) {
            ask(Tracker.Mal, "DELETE", "/anime/${x.media}/my_list_status")
            return
        }
        val body = buildJsonObject {
            put("query", "mutation (\$id: Int) { DeleteMediaListEntry(id: \$id) { deleted } }")
            putJsonObject("variables") { put("id", x.entry) }
        }
        if (ask(Tracker.AniList, "POST", "", body).path("data", "DeleteMediaListEntry", "deleted").bool != true) throw Unreachable()
    }

    /** Trakt asked as this profile, signed in where it is (what is only read takes no sign-in), for [app.harbor.core.titles.TraktComments]. */
    val traktSend: TraktSend = { method, path, body ->
        try {
            val r = if (method == "GET") calls.traktReading(profile, path) else calls.reply(profile, Tracker.Trakt, method, path, json = body?.let(Parser::parseToJsonElement))
            HttpReply(r.status, r.body).also { withContext(Dispatchers.Default) { it.json } }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            null
        }
    }
    fun aniListThreads(ids: TrackedIds): AniListThreads? = AniListThreads.of(calls, profile, ids)

    companion object {
        private fun poster(imdb: String?): String? = imdb?.let { "https://images.metahub.space/poster/small/$it/img" }

        /** MyAnimeList writes its times with an offset. */
        private fun offsetMs(s: String): Long? = runCatching { java.time.OffsetDateTime.parse(s).toInstant().toEpochMilli() }.getOrNull()

        internal fun oneDecimal(d: Double): String = String.format(Locale.US, "%.1f", d)

        internal fun sections(all: List<TrackedTitle>): List<TrackedList> =
            TrackedStatus.sections.map { s -> TrackedList(s, s.label, all.filter { it.status?.section == s }) }

        /** What Simkl said belongs together, for as long as the app runs. */
        private val related = java.util.concurrent.ConcurrentHashMap<Int, Set<Int>>()

        private const val COLLECTION =
            "query (\$userId: Int) { MediaListCollection(userId: \$userId, type: ANIME) { lists { status name isCustomList entries { " +
                "id status progress private media { id idMal title { romaji english native } coverImage { extraLarge large } bannerImage format episodes averageScore seasonYear } } } } }"
        private const val SAVE_ENTRY =
            "mutation (\$mediaId: Int, \$status: MediaListStatus, \$progress: Int, \$private: Boolean) { " +
                "SaveMediaListEntry(mediaId: \$mediaId, status: \$status, progress: \$progress, private: \$private) { id status progress private } }"
    }
}

/** What of the profile's library can go to Trakt. */
class WatchlistMove(items: List<Pair<String, String>>) {
    val films = ArrayList<JsonObject>()
    val shows = ArrayList<JsonObject>()
    var anime = 0
        private set
    val count: Int get() = films.size + shows.size

    init {
        for ((id, type) in items.filter { it.first.isNotEmpty() }.distinctBy { it.first }) {
            if (ANIME.matches(id)) { anime++; continue }
            val parts = id.split(':')
            val ids = if (IMDB.matches(id)) buildJsonObject { put("imdb", id) }
            else parts.getOrNull(2)?.toIntOrNull()?.takeIf { parts[0] == "tmdb" }?.let { n -> buildJsonObject { put("tmdb", n) } } ?: continue
            if (type == "series" || type == "tv" || type == "channel") shows += ids else films += ids
        }
    }

    companion object {
        private val ANIME = Regex("(kitsu|mal|anilist|anidb):.*")
        private val IMDB = Regex("tt\\d+")

        /** Why Trakt wouldn't; the number is the one the words may ask for. */
        fun words(e: Throwable): Pair<String, Int> {
            val status = (e as? Refused)?.status ?: return trKey("Couldn't reach Trakt. Check your connection and try again.") to 0
            return when {
                status == 401 -> trKey("Trakt sign-in expired. Reconnect Trakt in settings and try again.")
                status == 403 || status == 423 -> trKey("Trakt rejected the request (account locked or permission denied).")
                status == 420 -> trKey("Trakt account limit reached. Upgrade to Trakt VIP or trim your watchlist.")
                status == 429 -> trKey("Trakt is rate-limiting. Wait a minute and try again.")
                status >= 500 -> trKey("Trakt is having server trouble (HTTP {n}). Try again shortly.")
                else -> trKey("Trakt rejected the request (HTTP {n}).")
            } to status
        }
    }
}

/** Simkl's list as last read. */
@Serializable
internal data class SimklCache(val synced: String = "", val items: Map<String, Item> = emptyMap()) {
    @Serializable
    data class Item(
        val kind: String, val title: String, val year: Int? = null, val status: String, val added: String? = null, val poster: String? = null,
        val imdb: String? = null, val tmdb: Int? = null, val mal: Int? = null, val kitsu: Int? = null,
    ) {
        val isMovie: Boolean get() = kind == "movie"
        /** A film with an anime site's number is an anime film. */
        val isAnime: Boolean get() = kind == "anime" || isMovie && (mal != null || kitsu != null)

        /** Null for one no page here could be opened with. */
        fun tracked(): TrackedTitle? {
            val id = imdb ?: tmdb?.let { "tmdb:${if (isMovie) "movie" else "tv"}:$it" } ?: mal?.let { "mal:$it" } ?: kitsu?.let { "kitsu:$it" } ?: return null
            val art = poster?.let { "https://simkl.in/posters/${it}_m.jpg" } ?: imdb?.let { "https://images.metahub.space/poster/small/$it/img" }
            val s = TrackedStatus.entries.firstOrNull { it.simkl == status } ?: TrackedStatus.Planned
            val meta = Meta(id = id, type = if (isMovie) "movie" else "series", name = title, poster = art, releaseInfo = year?.toString(), imdb_id = imdb)
            return TrackedTitle(meta, date = added?.let(::isoMs)?.takeIf { it > 0 }, status = s, statuses = setOf(s))
        }
    }

    private class Node(val kind: String, val entry: JsonElement, val node: JsonObject, val id: Int)

    private fun nodes(page: JsonElement?): List<Node> = listOf("shows" to "show", "movies" to "movie", "anime" to "anime").flatMap { (list, kind) ->
        page.path(list).array.orEmpty().mapNotNull { e ->
            val n = (if (kind == "anime") e.path("anime").obj ?: e.path("show").obj ?: e.path("movie").obj else e.path(kind).obj) ?: return@mapNotNull null
            Node(kind, e, n, n["ids"].path("simkl").looseInt ?: return@mapNotNull null)
        }
    }

    fun take(page: JsonElement?): SimklCache {
        val next = items.toMutableMap()
        for (x in nodes(page)) {
            val old = next["${x.id}"]
            val ids = x.node["ids"]
            next["${x.id}"] = Item(
                kind = x.kind, title = x.node["title"].content ?: old?.title.orEmpty(), year = x.node["year"].looseInt ?: old?.year,
                status = x.entry.path("status").content ?: "plantowatch", added = x.entry.path("added_to_watchlist_at").content ?: old?.added,
                poster = x.node["poster"].content ?: old?.poster, imdb = ids.path("imdb").content ?: old?.imdb,
                tmdb = ids.path("tmdb").looseInt ?: old?.tmdb, mal = ids.path("mal").looseInt ?: old?.mal, kitsu = ids.path("kitsu").looseInt ?: old?.kitsu,
            )
        }
        return copy(items = next)
    }

    fun keepOnly(page: JsonElement?): SimklCache {
        if (page.obj == null) return this
        val there = nodes(page).map { "${it.id}" }.toSet()
        return copy(items = items.filterKeys { it in there })
    }

    /** By the anime's own number first: the seasons of one show share the show's. */
    fun status(ids: TrackedIds): TrackedStatus? {
        val mine = items.values.filter { it.isMovie == ids.isMovie || it.kind == "anime" }
        fun of(there: List<Item>): TrackedStatus? {
            val all = there.mapNotNull { i -> TrackedStatus.entries.firstOrNull { it.simkl != null && it.simkl == i.status } }.toSet()
            return TrackedStatus.sections.firstOrNull { it in all }
        }
        // With a number of its own, another season's place isn't this one's.
        if (ids.isAnime && ids.mal != null) return of(mine.filter { it.mal == ids.mal || it.mal == null && it.kitsu != null && it.kitsu == ids.kitsu })
        return of(mine.filter { it.imdb != null && it.imdb == ids.imdb || it.tmdb != null && it.tmdb == ids.tmdb })
    }

    fun lists(related: Map<Int, Set<Int>> = emptyMap()): SimklLists {
        val all = items.entries.sortedBy { it.key }.map { it.value }
        return SimklLists(
            movies = all.filter { it.isMovie && !it.isAnime }.mapNotNull { it.tracked() },
            shows = all.filter { it.kind == "show" }.mapNotNull { it.tracked() },
            anime = joined(groups(), related).mapNotNull(::franchise).sortedWith(compareBy(String.CASE_INSENSITIVE_ORDER) { it.meta.name }),
        )
    }

    /**
     * Simkl lists an anime season by season; here each show stands once, by the name without its
     * season, its seasons by their year and the shows by name.
     */
    fun groups(): List<List<Pair<Int, Item>>> = items.entries.mapNotNull { (k, v) -> k.toIntOrNull()?.takeIf { v.isAnime }?.let { it to v } }
        .sortedWith(compareBy({ it.second.year ?: 9999 }, { it.first }))
        .groupBy { Anime.franchiseKey(it.second.title) }.values.toList()
        .sortedWith(compareBy(String.CASE_INSENSITIVE_ORDER) { name(it) })

    companion object {
        private fun name(g: List<Pair<Int, Item>>): String = g.map { it.second.title }.minByOrNull { it.length }.orEmpty()

        /** The numbers a title's page at Simkl says it belongs with. */
        fun related(page: JsonElement?): Set<Int> = page.path("relations").array.orEmpty().mapNotNull { r ->
            if (r.path("is_direct").bool == false) null else r.path("ids", "simkl_id").looseInt ?: r.path("ids", "simkl").looseInt
        }.toSet()

        /** The groups whose first season is related to a title of another, as one. */
        fun joined(groups: List<List<Pair<Int, Item>>>, related: Map<Int, Set<Int>>): List<List<Pair<Int, Item>>> {
            if (related.isEmpty()) return groups
            val at = HashMap<Int, Int>()
            groups.forEachIndexed { i, g -> g.forEach { at.putIfAbsent(it.first, i) } }
            val parent = IntArray(groups.size) { it }
            fun root(n: Int): Int { var i = n; while (parent[i] != i) i = parent[i]; return i }
            groups.forEachIndexed { i, g ->
                for (to in g.firstOrNull()?.let { related[it.first] }.orEmpty()) {
                    val j = at[to] ?: continue
                    val a = root(i)
                    val b = root(j)
                    if (a != b) parent[maxOf(a, b)] = minOf(a, b)
                }
            }
            return groups.indices.groupBy(::root).toSortedMap().values.map { all ->
                if (all.size == 1) groups[all[0]] else all.flatMap { groups[it] }.sortedBy { it.second.year ?: 9999 }
            }
        }

        /** A show's card: the season being watched, or the first. */
        private fun franchise(group: List<Pair<Int, Item>>): TrackedTitle? {
            val seasons = group.map { it.second }
            val titles = seasons.mapNotNull { it.tracked() }
            val t = titles.filter { it.status == TrackedStatus.Watching }.maxByOrNull { it.date ?: 0 } ?: titles.firstOrNull() ?: return null
            val years = seasons.mapNotNull { it.year }
            val span = if (years.isEmpty()) t.meta.releaseInfo else if (years.min() == years.max()) "${years.min()}" else "${years.min()}-${years.max()}"
            return t.copy(
                meta = t.meta.copy(name = seasons.map { it.title }.minBy { it.length }, releaseInfo = span, poster = t.meta.poster ?: titles.firstNotNullOfOrNull { it.meta.poster }),
                date = titles.mapNotNull { it.date }.maxOrNull(), statuses = titles.mapNotNull { it.status }.toSet(),
            )
        }
    }
}
