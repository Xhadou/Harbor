package app.harbor.core.library

import app.harbor.core.base.tr
import app.harbor.core.base.trKey
import app.harbor.tv.Anime
import app.harbor.tv.LibItem
import app.harbor.tv.Meta
import app.harbor.tv.Parser
import app.harbor.tv.Tracker
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

// A profile's lists on Trakt, Simkl, MyAnimeList and AniList, as My Library shows and changes them.

/** How far the viewer is with a title, in the words the four services share. */
enum class TrackedStatus(private val key: String, val aniList: String, val mal: String?, val simkl: String?) {
    watching(trKey("Watching"), "CURRENT", "watching", "watching"),
    planned(trKey("Plan to Watch"), "PLANNING", "plan_to_watch", "plantowatch"),
    completed(trKey("Completed"), "COMPLETED", "completed", "completed"),
    rewatching(trKey("Rewatching"), "REPEATING", null, null),
    paused(trKey("On Hold"), "PAUSED", "on_hold", "hold"),
    dropped(trKey("Dropped"), "DROPPED", "dropped", "dropped");

    val label: String get() = tr(key)
    val section: TrackedStatus get() = if (this == rewatching) watching else this

    companion object {
        /** What a title can be set to there. */
        fun choices(t: Tracker): List<TrackedStatus> = if (t == Tracker.Mal) entries.filter { it.mal != null } else entries.toList()
        /** The page's sections: a rewatch stands with what is being watched. */
        val sections = listOf(watching, planned, completed, paused, dropped)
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

    /** As My Library sorts and groups it. */
    val saved: LibraryEntry
        get() = LibraryEntry(LibItem(meta.id, meta.name, meta.type, meta.poster), date = date, watched = false, point = null)
            .copy(year = meta.releaseInfo?.take(4)?.toIntOrNull())
}

/** An anime list's section: a status, or a list of the viewer's own by its name. */
data class TrackedList(val status: TrackedStatus? = null, val name: String, val items: List<TrackedTitle>) {
    val id: String get() = status?.name ?: "own:$name"
}

data class SimklLists(val movies: List<TrackedTitle> = emptyList(), val shows: List<TrackedTitle> = emptyList(), val anime: List<TrackedTitle> = emptyList())

/** What the lists need of the profile's sign-ins. `ask` throws when the service can't be asked. */
interface TrackerAccess {
    suspend fun ask(t: Tracker, method: String, path: String, json: JsonObject? = null, form: List<Pair<String, String>>? = null): JsonElement?
    /** The signed-in name, for Simkl's kept list; null when not connected. */
    fun username(t: Tracker): String?
    fun aniListUser(): Int?
}

private const val MAL_API = "https://api.myanimelist.net/v2"

/** `kept` is where Simkl's list stays between visits: it asks to be told what changed, not for everything. */
class TrackerLists(
    private val trackers: TrackerAccess,
    private val profile: String,
    private val kept: PeopleStore,
    private val pick: (english: String?, romaji: String?, native: String?) -> String? = { e, r, n -> e?.takeIf { it.isNotBlank() } ?: r ?: n },
) {
    private val relations = java.util.concurrent.ConcurrentHashMap<Int, Set<Int>>()

    /** The watchlist, newest first, and the last 200 of the history, each title once. */
    suspend fun trakt(): Pair<List<TrackedTitle>, List<TrackedTitle>> = coroutineScope {
        val saved = async { trackers.ask(Tracker.Trakt, "GET", "/sync/watchlist?sort_by=added&sort_how=desc") }
        val seen = async { trackers.ask(Tracker.Trakt, "GET", "/sync/history?limit=200") }
        val history = seen.await().jList().mapNotNull { traktTitle(it, it.jAt("type").jText() == "movie", "watched_at") }.distinctBy { it.id }
        val watchlist = saved.await().jList().mapNotNull { r ->
            val type = r.jAt("type").jText()
            if (type == "movie" || type == "show") traktTitle(r, type == "movie", "listed_at") else null
        }
        watchlist to history
    }

    private fun simklKey(): String? = trackers.username(Tracker.Simkl)?.let { "simkl.$profile.$it" }

    private fun simklCache(): SimklCache? = simklKey()?.let(kept::string)?.let { runCatching { Parser.decodeFromString(SimklCache.serializer(), it) }.getOrNull() }

    /** What Simkl's list held when last read, for the page to open with. */
    fun simklKept(): SimklLists? = simklCache()?.lists(relations)

    /** Asks what changed, and only for that. */
    suspend fun simkl(): SimklLists = simklItems().lists(relations)

    /** The anime once more, with the sequels and films joined that Simkl says belong together. Null where nothing changes. */
    suspend fun simklJoined(): List<TrackedTitle>? {
        val cache = simklCache() ?: return null
        val groups = cache.groups
        val before = HashMap(relations)
        if (groups.size <= 1) return null
        val wanted = groups.take(50).mapNotNull { it.firstOrNull() }.filter { it.first !in before }
        for (batch in wanted.chunked(10)) {
            coroutineScope {
                batch.map { (id, item) ->
                    async {
                        val page = try { trackers.ask(Tracker.Simkl, "GET", "/${if (item.isMovie) "movies" else "anime"}/$id") } catch (e: CancellationException) { throw e } catch (_: Exception) { null }
                        relations[id] = SimklCache.related(page)
                    }
                }.awaitAll()
            }
        }
        val joined = cache.lists(relations).anime
        return joined.takeIf { it != cache.lists(before).anime }
    }

    suspend fun simklItems(): SimklCache {
        val activities = checkNotNull(trackers.ask(Tracker.Simkl, "GET", "/sync/activities").jObj()) { "unreachable" }
        var cache = simklCache()
        val marker = activities["all"].jFull()
        if (cache != null && marker != null && cache.synced == marker) return cache
        if (cache != null && cache.synced.isNotEmpty()) {
            cache.take(trackers.ask(Tracker.Simkl, "GET", "/sync/all-items/?date_from=${queryPart(cache.synced)}&extended=full"))
            val since = isoInstant(cache.synced) ?: 0
            val removed = listOf("movies", "shows", "tv_shows", "anime").any { k -> activities[k].jAt("removed_from_list").jFull()?.let(::isoInstant)?.let { it > since } ?: false }
            if (removed) cache.keepOnly(trackers.ask(Tracker.Simkl, "GET", "/sync/all-items/?extended=simkl_ids_only"))
        } else {
            cache = SimklCache()
            for (kind in listOf("shows", "movies", "anime")) cache.take(trackers.ask(Tracker.Simkl, "GET", "/sync/all-items/$kind/?extended=full"))
        }
        cache.synced = marker.orEmpty()
        simklKey()?.let { kept.set(Parser.encodeToString(SimklCache.serializer(), cache), it) }
        return cache
    }

    suspend fun anime(t: Tracker): List<TrackedList> = if (t == Tracker.Mal) mal() else aniList()

    private suspend fun mal(): List<TrackedList> {
        var next: String? = "/users/@me/animelist?fields=my_list_status,num_episodes,mean,main_picture,alternative_titles,media_type&nsfw=true&limit=1000"
        val found = mutableListOf<TrackedTitle>()
        val seen = HashSet<Int>()
        while (next != null) {
            val page = trackers.ask(Tracker.Mal, "GET", next) ?: break
            for (e in page.jAt("data").jList()) {
                val n = e.jAt("node")
                val id = n.jAt("id").jInt() ?: continue
                val name = pick(n.jAt("alternative_titles").jAt("en").jFull(), n.jAt("title").jFull(), n.jAt("alternative_titles").jAt("ja").jFull()) ?: continue
                val s = n.jAt("my_list_status") ?: continue
                if (!seen.add(id)) continue
                val status = TrackedStatus.entries.firstOrNull { it.mal != null && it.mal == s.jAt("status").jText() } ?: continue
                val art = n.jAt("main_picture")
                found.add(TrackedTitle(
                    Meta(id = "mal:$id", type = if (n.jAt("media_type").jText() == "movie") "movie" else "series", name = name,
                        poster = art.jAt("large").jFull() ?: art.jAt("medium").jFull(), imdbRating = n.jAt("mean").jDouble()?.let(::oneDecimal)),
                    date = s.jAt("updated_at").jFull()?.let(::isoInstant), status = status,
                    progress = s.jAt("num_episodes_watched").jInt() ?: 0, total = n.jAt("num_episodes").jInt()?.takeIf { it > 0 }, media = id,
                ))
            }
            // Only ever MyAnimeList's own next page: the sign-in goes with it.
            next = page.jAt("paging").jAt("next").jFull()?.takeIf { it.startsWith("$MAL_API/") }?.removePrefix(MAL_API)
        }
        return sections(found)
    }

    private fun graphql(query: String, variables: JsonObject) = buildJsonObject {
        put("query", query)
        put("variables", variables)
    }

    private suspend fun aniList(): List<TrackedList> {
        val user = checkNotNull(trackers.aniListUser()) { "HTTP 401" }
        val collection = "query (\$userId: Int) { MediaListCollection(userId: \$userId, type: ANIME) { lists { status name isCustomList entries { id status progress private media { id idMal title { romaji english native } coverImage { extraLarge large } bannerImage format episodes averageScore seasonYear } } } } }"
        val answer = trackers.ask(Tracker.AniList, "POST", "", graphql(collection, buildJsonObject { put("userId", user) }))
        val mine = mutableListOf<TrackedTitle>()
        val own = mutableListOf<TrackedList>()
        val seen = HashSet<Int>()
        for (list in answer.jAt("data").jAt("MediaListCollection").jAt("lists").jList()) {
            val entries = list.jAt("entries").jList().mapNotNull(::aniListTitle)
            if (list.jAt("isCustomList").jBool() == true) {
                val name = list.jAt("name").jFull()?.trim()
                if (name != null && entries.isNotEmpty()) own.add(TrackedList(name = name, items = entries))
            } else {
                // The completed ones come split by format, some of them twice.
                mine.addAll(entries.filter { seen.add(it.media) })
            }
        }
        return sections(mine) + own
    }

    private fun aniListTitle(e: JsonElement): TrackedTitle? {
        val m = e.jAt("media")
        val id = m.jAt("id").jInt() ?: return null
        val entry = e.jAt("id").jInt() ?: return null
        val status = TrackedStatus.entries.firstOrNull { it.aniList == e.jAt("status").jText() } ?: return null
        val t = m.jAt("title")
        val name = pick(t.jAt("english").jFull(), t.jAt("romaji").jFull(), t.jAt("native").jFull()) ?: return null
        val meta = Meta(
            id = m.jAt("idMal").jInt()?.let { "mal:$it" } ?: "anilist:$id", type = if (m.jAt("format").jText() == "MOVIE") "movie" else "series", name = name,
            poster = m.jAt("coverImage").jAt("extraLarge").jFull() ?: m.jAt("coverImage").jAt("large").jFull(),
            background = m.jAt("bannerImage").jFull(), releaseInfo = m.jAt("seasonYear").jText(),
            imdbRating = m.jAt("averageScore").jDouble()?.let { oneDecimal(it / 10) },
        )
        return TrackedTitle(meta, status = status, progress = e.jAt("progress").jInt() ?: 0, total = m.jAt("episodes").jInt(), media = id, entry = entry, isPrivate = e.jAt("private").jBool() == true)
    }

    /** Changes an entry and returns it as the service then has it. Completing one puts it at its last episode. */
    suspend fun set(x: TrackedTitle, t: Tracker, status: TrackedStatus? = null, progress: Int? = null, isPrivate: Boolean? = null): TrackedTitle {
        val at = progress ?: if (status == TrackedStatus.completed) x.total else null
        if (t == Tracker.Mal) {
            val form = buildList {
                status?.mal?.let { add("status" to it) }
                at?.let { add("num_watched_episodes" to it.toString()) }
            }
            val saved = trackers.ask(Tracker.Mal, "PATCH", "/anime/${x.media}/my_list_status", form = form)
            val said = saved.jAt("status").jText()
            return x.copy(
                status = TrackedStatus.entries.firstOrNull { it.mal != null && it.mal == said } ?: status ?: x.status,
                progress = saved.jAt("num_episodes_watched").jInt() ?: at ?: x.progress,
            )
        }
        val query = "mutation (\$mediaId: Int, \$status: MediaListStatus, \$progress: Int, \$private: Boolean) { SaveMediaListEntry(mediaId: \$mediaId, status: \$status, progress: \$progress, private: \$private) { id status progress private } }"
        val v = buildJsonObject {
            put("mediaId", x.media)
            status?.let { put("status", it.aniList) }
            at?.let { put("progress", it) }
            isPrivate?.let { put("private", it) }
        }
        val saved = checkNotNull(trackers.ask(Tracker.AniList, "POST", "", graphql(query, v)).jAt("data").jAt("SaveMediaListEntry").jObj()) { "unreachable" }
        return x.copy(
            status = TrackedStatus.entries.firstOrNull { it.aniList == saved["status"].jText() } ?: x.status,
            progress = saved["progress"].jInt() ?: x.progress,
            isPrivate = saved["private"].jBool() ?: x.isPrivate,
            // Taking it off again asks for the number.
            entry = saved["id"].jInt() ?: x.entry,
        )
    }

    suspend fun remove(x: TrackedTitle, t: Tracker) {
        if (t == Tracker.Mal) {
            trackers.ask(t, "DELETE", "/anime/${x.media}/my_list_status")
            return
        }
        val gone = trackers.ask(Tracker.AniList, "POST", "", graphql("mutation (\$id: Int) { DeleteMediaListEntry(id: \$id) { deleted } }", buildJsonObject { put("id", x.entry) }))
        check(gone.jAt("data").jAt("DeleteMediaListEntry").jAt("deleted").jBool() == true) { "unreachable" }
    }

    companion object {
        private fun poster(imdb: String?) = imdb?.let { "https://images.metahub.space/poster/small/$it/img" }

        fun traktTitle(r: JsonElement, movie: Boolean, date: String): TrackedTitle? {
            val t = r.jAt(if (movie) "movie" else "show")
            val name = t.jAt("title").jFull() ?: return null
            val imdb = t.jAt("ids").jAt("imdb").jFull()
            val id = imdb ?: t.jAt("ids").jAt("tmdb").jInt()?.let { "tmdb:${if (movie) "movie" else "tv"}:$it" } ?: return null
            val meta = Meta(id = id, type = if (movie) "movie" else "series", name = name, poster = poster(imdb), releaseInfo = t.jAt("year").jText(), imdb_id = imdb)
            return TrackedTitle(meta, date = r.jAt(date).jFull()?.let(::isoInstant))
        }

        fun sections(all: List<TrackedTitle>): List<TrackedList> =
            TrackedStatus.sections.map { s -> TrackedList(s, s.label, all.filter { it.status?.section == s }) }
    }
}

/** Simkl's list as last read. */
@Serializable
class SimklCache(var synced: String = "", var items: Map<String, Item> = emptyMap()) {
    @Serializable
    data class Item(
        val kind: String,
        val title: String,
        val year: Int? = null,
        val status: String,
        val added: String? = null,
        val poster: String? = null,
        val imdb: String? = null,
        val tmdb: Int? = null,
        val mal: Int? = null,
        val kitsu: Int? = null,
    ) {
        val isMovie: Boolean get() = kind == "movie"
        /** A film with an anime site's number is an anime film. */
        val isAnime: Boolean get() = kind == "anime" || isMovie && (mal != null || kitsu != null)

        /** Null for one no page here could be opened with. */
        val tracked: TrackedTitle?
            get() {
                val id = imdb ?: tmdb?.let { "tmdb:${if (isMovie) "movie" else "tv"}:$it" } ?: mal?.let { "mal:$it" } ?: kitsu?.let { "kitsu:$it" } ?: return null
                val art = poster?.let { "https://simkl.in/posters/${it}_m.jpg" } ?: imdb?.let { "https://images.metahub.space/poster/small/$it/img" }
                val s = TrackedStatus.entries.firstOrNull { it.simkl == status } ?: TrackedStatus.planned
                val meta = Meta(id = id, type = if (isMovie) "movie" else "series", name = title, poster = art, releaseInfo = year?.toString(), imdb_id = imdb)
                return TrackedTitle(meta, date = added?.let(::isoInstant), status = s, statuses = setOf(s))
            }
    }

    private class Node(val kind: String, val entry: JsonElement, val node: JsonElement, val id: Int)

    private fun nodes(page: JsonElement?): List<Node> =
        listOf("shows" to "show", "movies" to "movie", "anime" to "anime").flatMap { (list, kind) ->
            page.jAt(list).jList().mapNotNull { e ->
                val n = if (kind == "anime") e.jAt("anime").jObj() ?: e.jAt("show").jObj() ?: e.jAt("movie").jObj() else e.jAt(kind).jObj()
                val id = n.jAt("ids").jAt("simkl").jInt() ?: return@mapNotNull null
                Node(kind, e, n!!, id)
            }
        }

    fun take(page: JsonElement?) {
        val next = items.toMutableMap()
        for (x in nodes(page)) {
            val old = next[x.id.toString()]
            val n = x.node
            val ids = n.jAt("ids")
            next[x.id.toString()] = Item(
                x.kind, n.jAt("title").jFull() ?: old?.title.orEmpty(), n.jAt("year").jInt() ?: old?.year, x.entry.jAt("status").jFull() ?: "plantowatch",
                x.entry.jAt("added_to_watchlist_at").jFull() ?: old?.added, n.jAt("poster").jFull() ?: old?.poster,
                ids.jAt("imdb").jFull() ?: old?.imdb, ids.jAt("tmdb").jInt() ?: old?.tmdb, ids.jAt("mal").jInt() ?: old?.mal, ids.jAt("kitsu").jInt() ?: old?.kitsu,
            )
        }
        items = next
    }

    fun keepOnly(page: JsonElement?) {
        if (page.jObj() == null) return
        val there = nodes(page).map { it.id.toString() }.toSet()
        items = items.filterKeys { it in there }
    }

    fun lists(related: Map<Int, Set<Int>> = emptyMap()): SimklLists {
        val all = items.toSortedMap().values
        return SimklLists(
            movies = all.filter { it.isMovie && !it.isAnime }.mapNotNull { it.tracked },
            shows = all.filter { it.kind == "show" }.mapNotNull { it.tracked },
            anime = joined(groups, related).mapNotNull { franchise(it) }.sortedWith(compareBy(String.CASE_INSENSITIVE_ORDER) { it.meta.name }),
        )
    }

    /** Simkl lists an anime season by season; here each show stands once, its seasons by year and the shows by name. */
    val groups: List<List<Pair<Int, Item>>>
        get() = grouped(items.filterValues { it.isAnime }.mapNotNull { (k, v) -> k.toIntOrNull()?.let { it to v } })

    companion object {
        /** The same of some of them, in the order they come. */
        fun franchises(all: List<Item>): List<TrackedTitle> = grouped(all.mapIndexed { i, item -> i to item }).mapNotNull { franchise(it) }

        private fun grouped(anime: List<Pair<Int, Item>>): List<List<Pair<Int, Item>>> =
            anime.sortedWith(compareBy<Pair<Int, Item>> { it.second.year ?: 9999 }.thenBy { it.first })
                .groupBy { Anime.franchiseKey(it.second.title) }.values.sortedWith(compareBy(String.CASE_INSENSITIVE_ORDER) { name(it) })

        private fun name(g: List<Pair<Int, Item>>): String = g.map { it.second.title }.minByOrNull { it.length }.orEmpty()

        /** The numbers a title's page at Simkl says it belongs with. */
        fun related(page: JsonElement?): Set<Int> = page.jAt("relations").jList().mapNotNull { r ->
            if (r.jAt("is_direct").jBool() == false) null else r.jAt("ids").jAt("simkl_id").jInt() ?: r.jAt("ids").jAt("simkl").jInt()
        }.toSet()

        /** The groups whose first season is related to a title of another, as one. */
        fun joined(groups: List<List<Pair<Int, Item>>>, related: Map<Int, Set<Int>>): List<List<Pair<Int, Item>>> {
            if (related.isEmpty()) return groups
            val at = HashMap<Int, Int>()
            groups.forEachIndexed { i, g -> g.forEach { at.putIfAbsent(it.first, i) } }
            val parent = IntArray(groups.size) { it }
            fun root(i: Int): Int {
                var x = i
                while (parent[x] != x) x = parent[x]
                return x
            }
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
            val titles = seasons.mapNotNull { it.tracked }
            val now = titles.filter { it.status == TrackedStatus.watching }.maxByOrNull { it.date ?: 0 }
            val t = now ?: titles.firstOrNull() ?: return null
            val years = seasons.mapNotNull { it.year }
            val span = if (years.isEmpty()) t.meta.releaseInfo else if (years.min() == years.max()) years.min().toString() else "${years.min()}-${years.max()}"
            return t.copy(
                meta = t.meta.copy(
                    name = seasons.map { it.title }.minByOrNull { it.length } ?: t.meta.name, releaseInfo = span,
                    poster = t.meta.poster ?: titles.firstNotNullOfOrNull { it.meta.poster },
                ),
                date = titles.mapNotNull { it.date }.maxOrNull(),
                statuses = titles.mapNotNull { it.status }.toSet(),
            )
        }
    }
}
