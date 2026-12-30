package app.harbor.core.browse

import app.harbor.core.base.tr
import app.harbor.core.base.trKey
import app.harbor.tv.Anime
import app.harbor.tv.Meta
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import java.util.Locale

/* The Anime page (anime.tsx, anime-rows.tsx, jikan.ts, anime-catalog-client.ts). */

private val SEASONS: List<Regex> = listOf(
    "\\s*[-:(]?\\s*(?:1st|2nd|3rd|4th|5th|6th|7th|8th|9th|10th|11th|12th|First|Second|Third|Fourth|Fifth|Sixth|Seventh|Eighth|Ninth|Tenth|Final|Last)\\s+(?:Season|Cour|Part|Chapter)\\b.*$",
    "\\s*[-:(]?\\s*Season\\s+[0-9]+\\b.*$",
    "\\s*[-:(]?\\s*S[0-9]+(?:\\s|\\)|:|$).*",
    "\\s*[-:(]?\\s*(?:Part|Cour|Chapter)\\s+[0-9]+\\b.*$",
    "\\s*[-:(]?\\s*(?:II|III|IV|V|VI|VII|VIII|IX|X)\\b[)\\s:-]*$",
).map { Regex(it, RegexOption.IGNORE_CASE) } + Regex("\\s+[-:(]*\\s*(?:19|20)[0-9]{2}[)\\s:]*$")

/** A title without the season or part it is of: "Bleach" for "Bleach Season 2". */
internal fun animeFranchiseName(name: String): String {
    var t = name
    for (re in SEASONS) t = t.replace(re, "")
    return t.replace(Regex("[\\s°'.\"’˚_:-]+$"), "").trim()
}

private const val JIKAN = "https://api.tenrai.org/v1"
private const val JIKAN_FALLBACK = "https://jikanfortheweebs.midnightignite.me/v4"

/**
 * MyAnimeList's lists, asked one after another with the pause each mirror wants. When the first
 * fails, the second stands in and the first is left alone for a minute. A list is kept six hours.
 */
class AnimeCatalogs(
    private val hideAdult: Boolean,
    private val naming: AnimeNaming = AnimeNaming.ENGLISH,
    private val clock: BrowseClock = BrowseClock(),
    private val fetch: Fetch = NetFetch,
    private val sleep: suspend (Long) -> Unit = { delay(it) },
) {
    private class Source(val base: String, val pause: Long, var next: Long = 0, var downUntil: Long = 0)

    private val sources = listOf(Source(JIKAN, 550), Source(JIKAN_FALLBACK, 1100))
    private val turn = Mutex()
    private val kept = java.util.concurrent.ConcurrentHashMap<String, Pair<Long, List<JsonObject>>>()

    /** A page of a list as cards, each show once by its first season. The cards are `mal:N`. */
    suspend fun list(path: String, page: Int = 1): List<Meta> = cards(raw(path, page))

    fun cards(items: List<JsonObject>): List<Meta> {
        // The TV's reader goes by the English name: the profile's own is put there.
        val named = if (naming == AnimeNaming.ENGLISH) items else items.map { o ->
            val name = naming.pick(o.content("title_english"), o.content("title"), o.content("title_japanese"))
            if (name == null) o else JsonObject(o + ("title_english" to JsonPrimitive(name)))
        }
        return Anime.parse(JsonObject(mapOf("data" to JsonArray(named))))
    }

    /** The entries as they came, adult ones left out. */
    suspend fun raw(path: String, page: Int = 1, limit: Int = 25): List<JsonObject> {
        val address = path + (if ('?' in path) "&" else "?") + "limit=$limit&sfw=true&page=$page"
        kept[address]?.let { if (it.first > clock.now()) return it.second }
        val all = turn.withLock { ask(address) }
        val items = all.filter { !hideAdult || !AdultText.matches(it.content("title_english"), it.content("title"), it.content("title_japanese")) }
        // Searches would push the page's own lists out.
        if ("q=" !in path) kept[address] = (clock.now() + 6 * 3_600_000L) to items
        return items
    }

    private suspend fun ask(address: String): List<JsonObject> {
        var failure: BrowseFailure = BrowseFailure.Unreachable
        for (source in sources.filter { it.downUntil <= clock.now() }) {
            val wait = source.next - clock.now()
            if (wait > 0) sleep(wait)
            val answer = withTimeoutOrNull(12_000) {
                try {
                    fetch.get(source.base + address, mapOf("Accept" to "application/json"))
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    null
                }
            }
            source.next = clock.now() + source.pause
            val list = answer?.takeIf { it.ok }?.json?.obj()?.arr("data")
            if (list != null) {
                source.downUntil = 0
                return list.mapNotNull { it.obj() }
            }
            if (answer != null) failure = BrowseFailure.Refused(answer.status)
            // A bad question says nothing about the mirror; a busy one is soon free again.
            source.downUntil = clock.now() + when (answer?.status) {
                400, 404, 422 -> 0L
                429 -> 2000L
                else -> 60_000L
            }
        }
        throw failure
    }

    /** jikan.ts `jikanUnderratedGems`: well liked, little seen, the first of their series. */
    suspend fun gems(page: Int): List<Meta> {
        val path = "/anime?order_by=members&sort=asc&min_score=7.8&type=tv"
        val both = raw(path, page * 2 - 1) + raw(path, page * 2)
        val seen = HashSet<Int>()
        val good = both.filter { a ->
            val id = a.int("mal_id") ?: return@filter false
            if ((a.int("members") ?: 0) > 350_000 || (a.int("scored_by") ?: 0) < 4000) return@filter false
            val names = listOf("title_english", "title", "title_japanese").mapNotNull { a.content(it) }
            names.none { sequel.containsMatchIn(it) } && seen.add(id)
        }
        return cards(good.sortedByDescending { it.num("score") ?: 0.0 })
    }

    private companion object {
        val sequel = Regex(
            "\\b(?:1st|2nd|3rd|4th|5th|6th|7th|8th|9th|10th|11th|12th|Final|Last|Second|Third|Fourth|Fifth|Sixth|Seventh|Eighth|Ninth|Tenth)\\s+(?:Season|Cour|Part)\\b|\\bSeason\\s+\\d+\\b|\\bS\\d+\\b|\\b(?:Part|Cour)\\s+\\d+\\b|\\s(?:II|III|IV|V|VI|VII|VIII|IX|X)$",
            RegexOption.IGNORE_CASE,
        )
    }
}

/**
 * AniList's public charts and search. Its limit is shared by everything asked without a sign-in,
 * so once it says stop, nothing is asked for a minute.
 */
class AniListBrowse(
    val naming: AnimeNaming = AnimeNaming.ENGLISH,
    private val clock: BrowseClock = BrowseClock(),
    private val fetch: Fetch = NetFetch,
) {
    @Volatile private var quietUntil = 0L

    suspend fun ask(query: String, variables: JsonObject, token: String? = null): JsonObject {
        if (token == null && quietUntil > clock.now()) throw BrowseFailure.Refused(429)
        val headers = buildMap {
            put("Accept", "application/json")
            put("Content-Type", "application/json")
            if (token != null) put("Authorization", "Bearer $token")
        }
        val body = JsonObject(mapOf("query" to JsonPrimitive(query), "variables" to variables)).toString()
        val r = try {
            fetch.send("https://graphql.anilist.co", headers, body)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            throw BrowseFailure.Unreachable
        }
        if (r.status == 429 && token == null) quietUntil = clock.now() + 60_000
        val data = r.json?.obj()?.obj("data")
        if (!r.ok || data == null) throw BrowseFailure.Refused(r.status)
        return data
    }

    /** `sort`: "TRENDING_DESC", "SCORE_DESC"; fifty at most a page. What isn't out yet is left out. */
    suspend fun chart(sort: String, count: Int = 50, page: Int = 1): List<Media> {
        val data = ask(
            "query (\$page: Int, \$count: Int, \$sort: [MediaSort]) { Page(page: \$page, perPage: \$count) { media(type: ANIME, sort: \$sort, isAdult: false) { $FIELDS } } }",
            JsonObject(mapOf("page" to JsonPrimitive(page), "count" to JsonPrimitive(count), "sort" to JsonArray(listOf(JsonPrimitive(sort))))),
        )
        return media(data).filterNot { it.unreleased }
    }

    suspend fun search(text: String, count: Int): List<Media> = media(
        ask(
            "query (\$q: String, \$count: Int) { Page(perPage: \$count) { media(search: \$q, type: ANIME, sort: SEARCH_MATCH) { $FIELDS } } }",
            JsonObject(mapOf("q" to JsonPrimitive(text), "count" to JsonPrimitive(count))),
        ),
    )

    private fun media(data: JsonObject): List<Media> = data.obj("Page")?.arr("media").orEmpty().mapNotNull { Media.read(it, naming) }

    data class Media(val meta: Meta, val format: String?, val country: String?, val unreleased: Boolean) {
        companion object {
            /** to-meta.ts: by its MyAnimeList id where it has one. */
            fun read(j: JsonElement?, naming: AnimeNaming = AnimeNaming.ENGLISH): Media? {
                val o = j.obj() ?: return null
                val id = o.int("id") ?: return null
                val t = o.obj("title") ?: return null
                val name = naming.pick(t.content("english"), t.content("romaji") ?: t.content("userPreferred"), t.content("native")) ?: return null
                val format = o.content("format")
                val cover = o.obj("coverImage")
                val meta = Meta(
                    id = o.int("idMal")?.let { "mal:$it" } ?: "anilist:$id", type = if (format == "MOVIE") "movie" else "series", name = name,
                    poster = cover?.content("large") ?: cover?.content("extraLarge"), background = o.content("bannerImage"),
                    description = o.content("description")?.replace(Regex("<br\\s*/?>", RegexOption.IGNORE_CASE), " ")
                        ?.replace(Regex("<[^>]+>"), "")?.replace(Regex("\\s+"), " ")?.trim(),
                    releaseInfo = o.int("seasonYear")?.toString(),
                    imdbRating = o.num("averageScore")?.let { String.format(Locale.ROOT, "%.1f", it / 10) },
                )
                return Media(meta, format, o.content("countryOfOrigin"), o.content("status") == "NOT_YET_RELEASED")
            }
        }
    }

    companion object {
        const val FIELDS = "id idMal title { romaji english native userPreferred } coverImage { extraLarge large } bannerImage format averageScore seasonYear countryOfOrigin description status"
    }
}

/** A titled list of the profile's own. */
data class AnimeShelf(val key: String, val title: String, val items: List<Meta>)

/** The profile's own MyAnimeList or AniList lists as rows ("Your MAL: Watching"). */
object AnimeShelves {
    private val mal = listOf(
        Triple("watching", "Watching", "watching"), Triple("planning", "Plan to Watch", "plan_to_watch"),
        Triple("completed", "Completed", "completed"), Triple("onhold", "On Hold", "on_hold"), Triple("dropped", "Dropped", "dropped"),
    )
    private val aniList = listOf(
        Triple("watching", "Watching", listOf("CURRENT", "REPEATING")), Triple("planning", "Plan to Watch", listOf("PLANNING")),
        Triple("completed", "Completed", listOf("COMPLETED")), Triple("paused", "On Hold", listOf("PAUSED")),
        Triple("dropped", "Dropped", listOf("DROPPED")),
    )

    private fun yourMal(state: String) = "Your MAL: $state"
    private fun yourAniList(state: String) = "Your AniList: $state"

    /** `entries` are the `data` of every page of `/users/@me/animelist`. */
    fun ofMal(entries: List<JsonElement>, naming: AnimeNaming = AnimeNaming.ENGLISH): List<AnimeShelf> {
        val seen = HashSet<Int>()
        val all = entries.mapNotNull { e ->
            val n = e.obj()?.obj("node") ?: return@mapNotNull null
            val id = n.int("id") ?: return@mapNotNull null
            val other = n.obj("alternative_titles")
            val name = naming.pick(other?.content("en"), n.content("title"), other?.content("ja")) ?: return@mapNotNull null
            val s = n.obj("my_list_status") ?: return@mapNotNull null
            val status = s.content("status") ?: return@mapNotNull null
            if (!seen.add(id)) return@mapNotNull null
            val art = n.obj("main_picture")
            val meta = Meta(
                id = "mal:$id", type = if (n.content("media_type") == "movie") "movie" else "series", name = name,
                poster = art?.content("large") ?: art?.content("medium"),
                imdbRating = n.num("mean")?.let { String.format(Locale.ROOT, "%.1f", it) },
            )
            Triple(status, s.content("updated_at") ?: "", meta)
        }
        return mal.mapNotNull { (key, title, status) ->
            var of = all.filter { it.first == status }
            if (key == "watching" || key == "completed") of = of.sortedByDescending { dateMs(it.second) ?: 0L }
            if (of.isEmpty()) null else AnimeShelf("mal:$key", yourMal(title), of.map { it.third })
        }
    }

    /** The five states, then the profile's custom lists by their names. */
    fun ofAniList(data: JsonObject, naming: AnimeNaming = AnimeNaming.ENGLISH): List<AnimeShelf> {
        val by = HashMap<String, MutableList<Meta>>()
        val custom = mutableListOf<AnimeShelf>()
        val seen = HashSet<Int>()
        for (list in data.obj("MediaListCollection")?.arr("lists").orEmpty().mapNotNull { it.obj() }) {
            val entries = list.arr("entries").orEmpty().mapNotNull { it.obj()?.get("media")?.takeIf { m -> m !is JsonNull } }
            if (list.bool("isCustomList") == true) {
                val metas = entries.mapNotNull { AniListBrowse.Media.read(it, naming)?.meta }
                val name = list.content("name")?.trim()
                if (name != null && metas.isNotEmpty()) custom.add(AnimeShelf("anilist:custom:$name", yourAniList(name), metas))
            } else {
                val status = list.content("status") ?: continue
                by.getOrPut(status) { mutableListOf() }.addAll(
                    entries.mapNotNull { m ->
                        val id = m.obj()?.int("id") ?: return@mapNotNull null
                        if (!seen.add(id)) null else AniListBrowse.Media.read(m, naming)?.meta
                    },
                )
            }
        }
        return aniList.mapNotNull { (key, title, states) ->
            val metas = states.flatMap { by[it].orEmpty() }
            if (metas.isEmpty()) null else AnimeShelf("anilist:$key", yourAniList(title), metas)
        } + custom
    }
}

/** One row of the Anime page before it is loaded; [load] takes a page from 1. */
class AnimeRow(
    val key: String,
    /** In English: [RowNames] says it in the person's language. */
    val title: String,
    val pool: String? = null,
    val ranked: Boolean = false,
    val repeats: Boolean = false,
    val pages: Boolean = true,
    val load: suspend (Int) -> List<Meta>,
)

/** The Anime page. Addons' rows, pinned rows and kids are the caller's. */
class AnimePage(
    private val options: BrowseOptions,
    private val catalogs: AnimeCatalogs,
    private val aniList: AniListBrowse,
    private val fetch: Fetch = NetFetch,
) {
    fun rows(): List<AnimeRow> {
        fun mal(key: String, title: String, path: String, pool: String = "general", ranked: Boolean = false, whole: Boolean = false) =
            AnimeRow(key, title, pool, ranked, repeats = whole) { catalogs.list(path, it) }
        fun chart(key: String, title: String, sort: String, pages: Int) =
            AnimeRow(key, title, repeats = true, pages = pages > 1) { if (it > pages) emptyList() else franchises(aniList.chart(sort, page = it)) }
        fun era(from: Int, title: String) =
            mal("era-${from}s", title, "/anime?start_date=$from-01-01&end_date=${from + 9}-12-31&order_by=score&sort=desc&min_score=7.5", "era")
        fun genre(key: String, title: String, id: Int) = mal("genre-$key", title, "/anime?genres=$id&order_by=score&sort=desc&min_score=7", "genre")
        return listOf(
            chart("anilistTrending", trKey("Trending on AniList"), "TRENDING_DESC", 1),
            chart("anilistTop100", trKey("Top 100 on AniList"), "SCORE_DESC", 2),
            mal("airing", trKey("Airing Now"), "/seasons/now"),
            mal("top-airing", trKey("Top Airing on MAL"), "/top/anime?filter=airing", ranked = true),
            mal("upcoming", trKey("Upcoming Season"), "/seasons/upcoming", whole = true),
            mal("top-tv", trKey("Top Series on MAL"), "/top/anime?type=tv", ranked = true),
            mal("top-movies", trKey("Top Movies on MAL"), "/top/anime?type=movie"),
            mal("popular", trKey("Most Popular on MAL"), "/top/anime?filter=bypopularity"),
            mal("all-time", trKey("Top Rated on MAL"), "/top/anime"),
            AnimeRow("gems", trKey("Hidden Gems on MAL"), "general") { catalogs.gems(it) },
            era(2020, trKey("2020s Hits")), era(2010, trKey("2010s Classics")), era(2000, trKey("2000s Era")), era(1990, trKey("Foundation Years (90s)")),
            genre("action", trKey("Action & Adventure"), 1), genre("romance", trKey("Romance"), 22), genre("slice", trKey("Slice of Life"), 36),
            genre("mecha", trKey("Mecha"), 18), genre("fantasy", trKey("Fantasy"), 10), genre("scifi", trKey("Sci-Fi"), 24),
            genre("psych", trKey("Psychological"), 40), genre("horror", trKey("Horror & Supernatural"), 14),
        )
    }

    /** The big picture; [seen] says what was watched. */
    suspend fun hero(seen: (Meta) -> Boolean = { false }): List<Meta> {
        val all = franchises(aniList.chart("TRENDING_DESC").filter { (it.country ?: "") !in options.hiddenOrigins }).filter { it.background != null }
        val new = if (options.hideWatchedAnime) all.filterNot(seen) else all
        return new.ifEmpty { all }.take(12)
    }

    /** The profile's lists where it is signed in. Throws when neither could be read; a kid's page asks for none. */
    suspend fun shelves(malToken: String?, aniListToken: String?, aniListUser: Int?): List<AnimeShelf> = coroutineScope {
        val mine = async { runCatching { malToken?.let { malShelves(it) }.orEmpty() } }
        val theirs = async { runCatching { if (aniListToken != null && aniListUser != null) aniListShelves(aniListToken, aniListUser) else emptyList() } }
        val both = listOf(mine.await(), theirs.await())
        val out = both.flatMap { it.getOrNull().orEmpty() }
        if (out.isEmpty()) both.firstNotNullOfOrNull { it.exceptionOrNull() }?.let { throw it }
        out
    }

    private suspend fun malShelves(access: String): List<AnimeShelf> {
        val base = "https://api.myanimelist.net/v2/users/@me/animelist"
        var next: String? = "$base?fields=my_list_status,mean,main_picture,alternative_titles,media_type&nsfw=${!options.hideAdult}&limit=1000"
        val entries = mutableListOf<JsonElement>()
        // Only ever MyAnimeList's own next page: the sign-in goes with it.
        while (next != null && next.startsWith(base)) {
            val r = try {
                fetch.get(next, mapOf("Accept" to "application/json", "Authorization" to "Bearer $access"))
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                throw BrowseFailure.Unreachable
            }
            val o = r.json?.obj()
            if (!r.ok || o == null) throw BrowseFailure.Refused(r.status)
            entries.addAll(o.arr("data").orEmpty())
            next = o.obj("paging")?.content("next")
        }
        return AnimeShelves.ofMal(entries, options.animeNaming)
    }

    private suspend fun aniListShelves(access: String, user: Int): List<AnimeShelf> {
        val data = aniList.ask(
            "query (\$user: Int) { MediaListCollection(userId: \$user, type: ANIME) { lists { status name isCustomList entries { media { ${AniListBrowse.FIELDS} } } } } }",
            JsonObject(mapOf("user" to JsonPrimitive(user))), access,
        )
        val own = AnimeShelves.ofAniList(data, options.animeNaming)
        // What others liked after them comes first; without it the lists stand alone.
        val lists = data.obj("MediaListCollection")?.arr("lists").orEmpty().mapNotNull { it.obj() }
        fun ids(l: JsonObject) = l.arr("entries").orEmpty().mapNotNull { it.obj()?.obj("media")?.int("id") }
        val seeds = listOf("COMPLETED", "CURRENT", "REPEATING").flatMap { s ->
            lists.filter { it.content("status") == s && it.bool("isCustomList") != true }.flatMap(::ids)
        }
        val recommended = try {
            aniList.recommended(seeds, lists.flatMap(::ids).toSet())
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            emptyList()
        }
        val liked = franchises(recommended).filter { !options.hideAdult || !AdultText.matches(it.name) }
        return (if (liked.size >= 4) listOf(AnimeShelf("anilist:recommended", tr("Recommended for you"), liked.take(40))) else emptyList()) + own
    }

    companion object {
        /** Each show once, by the name without its season. */
        fun franchises(list: List<AniListBrowse.Media>): List<Meta> {
            val seen = HashSet<String>()
            return list.mapNotNull { m ->
                if (!seen.add(Anime.franchiseKey(m.meta.name))) null else m.meta.copy(name = animeFranchiseName(m.meta.name))
            }
        }
    }
}
