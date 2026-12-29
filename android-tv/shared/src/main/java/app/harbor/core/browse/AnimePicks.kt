package app.harbor.core.browse

import app.harbor.core.base.trKey
import app.harbor.tv.Anime
import app.harbor.tv.Meta
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.isActive
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/** "Tune anime": which genres a profile wants more of, and what it doesn't want to be shown. */
data class AnimeTuning(
    /** In the order they were ticked: the first three count. */
    val genres: List<Int> = emptyList(),
    val hiddenOrigins: List<String> = listOf("CN"),
    val hideWatched: Boolean = true,
) {
    fun toggleGenre(id: Int): AnimeTuning = copy(genres = if (id in genres) genres - id else genres + id)
    fun toggleOrigin(code: String): AnimeTuning = copy(hiddenOrigins = if (code in hiddenOrigins) hiddenOrigins - code else hiddenOrigins + code)

    /** The settings as the released app writes them. */
    fun changes(now: Long): List<Pair<String, kotlinx.serialization.json.JsonElement>> = listOf(
        "animeFavoriteGenres" to JsonArray(genres.map { JsonPrimitive(it) }),
        "animeExcludeOrigins" to JsonArray(hiddenOrigins.map { JsonPrimitive(it) }),
        "animeHideWatchedPicks" to JsonPrimitive(hideWatched),
        "animePicksDismissedAt" to JsonPrimitive(now),
    )

    companion object {
        fun from(s: JsonObject?) = AnimeTuning(
            s?.arr("animeFavoriteGenres")?.mapNotNull { it.text()?.toIntOrNull() }.orEmpty(),
            s?.strings("animeExcludeOrigins") ?: listOf("CN"),
            s?.bool("animeHideWatchedPicks") ?: true,
        )

        val genres: List<Pair<Int, String>> = listOf(
            1 to trKey("Action"), 2 to trKey("Adventure"), 4 to trKey("Comedy"), 8 to trKey("Drama"), 10 to trKey("Fantasy"), 24 to trKey("Sci-Fi"),
            22 to trKey("Romance"), 36 to trKey("Slice of Life"), 37 to trKey("Supernatural"), 7 to trKey("Mystery"), 40 to trKey("Psychological"),
            14 to trKey("Horror"), 41 to trKey("Thriller"), 18 to trKey("Mecha"), 30 to trKey("Sports"), 19 to trKey("Music"),
        )
        val origins: List<Pair<String, String>> = listOf("CN" to trKey("Chinese (Donghua)"), "KR" to trKey("Korean (Aeni)"), "TW" to trKey("Taiwanese"))
    }
}

/**
 * "Top Picks for You" on the Anime page: what others liked after the profile's own shows, its
 * genres, and what is new; one entry a series, others on each visit.
 */
class AnimePicks(private val skip: (Meta) -> Boolean) {
    sealed class From {
        data object Sequel : From()
        data class Liked(val at: Int, val of: Int) : From()
        data object Genre : From()
        data object New : From()
        data object Airing : From()
        data object Top : From()
    }

    private class Pick(val meta: Meta, var score: Double)

    private val by = HashMap<String, Pick>()

    val count: Int get() = by.size

    /** What there is when everything else was shown lately: only what isn't there yet, whatever `skip` says. */
    fun fill(l: List<Meta>, gone: (Meta) -> Boolean) {
        for (m in l) {
            val key = Anime.franchiseKey(m.name)
            if (count < MOST && key !in by && !gone(m)) by[key] = Pick(m.copy(name = animeFranchiseName(m.name)), 3.0)
        }
    }

    fun add(m: Meta, from: From) {
        if (skip(m)) return
        val score = when (from) {
            From.Sequel -> 100.0
            is From.Liked -> 40 + maxOf(0, from.of - from.at) * 0.5
            From.Genre -> 20.0
            From.New -> 5.0
            From.Airing -> 3.0
            From.Top -> 2.0
        }
        val key = Anime.franchiseKey(m.name)
        val had = by[key]
        if (had != null) had.score += score else by[key] = Pick(m.copy(name = animeFranchiseName(m.name)), score)
    }

    fun ranked(seed: UInt): List<Meta> =
        by.map { (key, v) -> Triple(v, Chance.Numbers(seed, key).next(), key) }
            .sortedWith(compareByDescending<Triple<Pick, Double, String>> { it.first.score }.thenBy { it.second }.thenBy { it.third })
            .take(MOST).map { it.first.meta }

    companion object {
        const val MOST = 24

        /** `day` and the visit's number, so that no two visits put them in the same order. */
        fun seed(day: Int, visit: Int): UInt = (day * 1000 + visit).toUInt()

        fun page(key: String, day: UInt): Int = 1 + Chance.Numbers(day, key).index(3)
    }
}

/** Which picks were shown when, so that nothing comes back within three days. */
@kotlinx.serialization.Serializable
data class ShownPicks(val visits: Int = 0, val turns: List<Turn> = emptyList()) {
    @kotlinx.serialization.Serializable
    data class Turn(val at: Long, val keys: List<String>)

    fun show(names: List<String>, at: Long = System.currentTimeMillis()): ShownPicks =
        if (names.isEmpty()) copy(visits = visits + 1)
        else ShownPicks(visits + 1, (turns + Turn(at, names.map { Anime.franchiseKey(it) })).takeLast(12))

    fun recent(now: Long): Set<String> = turns.filter { now - it.at < 3 * DAY_MS }.flatMap { it.keys }.toSet()
}

private val Meta.malNumber: Int? get() = if (id.startsWith("mal:")) id.drop(4).takeWhile { it != ':' }.toIntOrNull() else null

private inline fun <T> quietly(block: () -> T): T? =
    try {
        block()
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        null
    }

/** Gathers the picks. A kid's page has none: the caller doesn't ask. */
class AnimePicker(
    private val options: BrowseOptions,
    private val catalogs: AnimeCatalogs,
    private val aniList: AniListBrowse,
    private val clock: BrowseClock = BrowseClock(),
    private val fetch: Fetch = NetFetch,
) {
    /**
     * [watching] is what is part-way (newest first), [finished] what was seen to its end; [hero]
     * stands in the big picture already, [shown] was offered before. [refused] are ids the profile
     * turned down, [seen] says what was watched.
     */
    suspend fun picks(
        tuning: AnimeTuning,
        watching: List<Meta>,
        finished: List<Meta> = emptyList(),
        hero: List<Meta>,
        refused: Set<String> = emptySet(),
        seen: (Meta) -> Boolean = { false },
        shown: ShownPicks = ShownPicks(),
    ): List<Meta> {
        val held = (watching + finished + hero).map { Anime.franchiseKey(it.name) }.toSet()
        val blocked = held + shown.recent(clock.now())
        val picks = AnimePicks { Anime.franchiseKey(it.name) in blocked || it.id in refused || seen(it) }
        val day = clock.dailySeed.toUInt()
        val genres = tuning.genres.take(3)
        suspend fun list(path: String, page: Int = 1): List<Meta> = quietly { catalogs.list(path, page) }.orEmpty()
        suspend fun genre(id: Int, page: Int) = list("/anime?genres=$id&order_by=score&sort=desc&min_score=7", page)

        val liked = othersLiked(watching)
        liked.forEachIndexed { i, m -> picks.add(m, AnimePicks.From.Liked(i, liked.size)) }
        val lists = genres.map { genre(it, AnimePicks.page("g$it", day)) }
        for (i in 0 until (lists.maxOfOrNull { it.size } ?: 0)) for (l in lists) if (i < l.size) picks.add(l[i], AnimePicks.From.Genre)
        for (m in list("/anime?order_by=start_date&sort=desc&status=airing&min_score=6", AnimePicks.page("new", day))) picks.add(m, AnimePicks.From.New)
        for (m in list("/top/anime?filter=airing", AnimePicks.page("airing", day))) picks.add(m, AnimePicks.From.Airing)
        for (m in sequels(finished)) picks.add(m, AnimePicks.From.Sequel)
        var page = 2
        while (picks.count < AnimePicks.MOST && page <= 5 && currentCoroutineContext().isActive) {
            for (g in genres) for (m in genre(g, page)) picks.add(m, AnimePicks.From.Top)
            if (page == 2) for (m in list("/top/anime")) picks.add(m, AnimePicks.From.Top)
            if (page == 3) for (m in list("/top/anime?filter=bypopularity")) picks.add(m, AnimePicks.From.Top)
            page++
        }
        if (picks.count < AnimePicks.MOST) {
            picks.fill(list("/top/anime?filter=airing")) { Anime.franchiseKey(it.name) in held || it.id in refused || seen(it) }
        }
        val ranked = picks.ranked(AnimePicks.seed(clock.dayIndex, shown.visits))
        if (tuning.hiddenOrigins.isEmpty()) return ranked
        val from = aniList.countries(ranked.mapNotNull { it.malNumber })
        return ranked.filterNot { m -> m.malNumber?.let { from[it] }?.let { it in tuning.hiddenOrigins } ?: false }
    }

    /** What MyAnimeList's viewers recommend after each of the last six. */
    suspend fun othersLiked(watching: List<Meta>): List<Meta> {
        val seeds = watching.take(6).filter { it.name.isNotEmpty() && (it.id.startsWith("kitsu:") || it.id.startsWith("mal:")) }
        val own = seeds.map { Anime.franchiseKey(it.name) }.toSet()
        val meta = LinkedHashMap<String, Meta>()
        val score = HashMap<String, Double>()
        for (s in seeds) {
            val id = malId(s) ?: continue
            val raw = quietly { catalogs.raw("/anime/$id/recommendations") } ?: continue
            val pool = catalogs.cards(
                raw.sortedByDescending { it.int("votes") ?: 0 }.mapNotNull { it.obj("entry") }.filter { it.int("mal_id") != null }.take(12),
            )
            pool.forEachIndexed { i, m ->
                val key = Anime.franchiseKey(m.name)
                if (key !in own) {
                    meta.putIfAbsent(key, m)
                    score[key] = (score[key] ?: 0.0) + 1 + (12 - i) * 0.05
                }
            }
        }
        return meta.entries.sortedByDescending { score[it.key] }.map { it.value }
    }

    private suspend fun malId(m: Meta): Int? {
        m.malNumber?.let { return it }
        val q = formEncoded(animeFranchiseName(m.name)).replace("+", "%20")
        return quietly { catalogs.raw("/anime?q=$q&order_by=popularity&sort=asc", limit = 1) }?.firstOrNull()?.int("mal_id")
    }

    /** What follows on from what was finished, by Kitsu. */
    private suspend fun sequels(finished: List<Meta>): List<Meta> {
        val ids = finished.take(6).mapNotNull { m ->
            if (m.id.startsWith("kitsu:")) m.id.removePrefix("kitsu:").takeWhile { it != ':' }.toIntOrNull() else null
        }
        val out = mutableListOf<Meta>()
        for (id in ids) {
            val r = quietly {
                fetch.get("https://kitsu.io/api/edge/anime/$id/media-relationships?include=destination&page%5Blimit%5D=12", mapOf("Accept" to "application/vnd.api+json"))
            }
            val j = r?.takeIf { it.ok }?.json?.obj() ?: continue
            val shows = HashMap<String, JsonObject>()
            for (i in j.arr("included").orEmpty().mapNotNull { it.obj() }) {
                if (i.content("type") != "anime") continue
                val n = i.content("id") ?: continue
                i.obj("attributes")?.let { shows[n] = it }
            }
            for (e in j.arr("data").orEmpty().mapNotNull { it.obj() }) {
                val role = e.obj("attributes")?.str("role") ?: continue
                if (role !in sequelRoles) continue
                val to = e.obj("relationships")?.obj("destination")?.obj("data")?.get("id").text() ?: continue
                val a = shows[to] ?: continue
                val titles = a.obj("titles")
                val name = options.animeNaming.pick(titles?.content("en"), titles?.content("en_jp") ?: a.content("canonicalTitle"), titles?.content("ja_jp")) ?: continue
                out.add(
                    Meta(
                        id = "kitsu:$to", type = if (a.content("subtype") == "movie") "movie" else "series", name = name,
                        poster = a.obj("posterImage")?.content("large") ?: a.obj("posterImage")?.content("original"),
                        background = a.obj("coverImage")?.content("original"), description = a.content("synopsis"),
                        releaseInfo = a.content("startDate")?.take(4),
                    ),
                )
            }
        }
        return out.filter { it.poster != null && (!options.hideAdult || !AdultText.matches(it.name)) }
    }

    private companion object {
        val sequelRoles = setOf("sequel", "side_story", "parent_story", "spinoff", "spin_off")
    }
}

/** Where shows were made ("CN"), by their MyAnimeList numbers; what isn't known is left out. */
suspend fun AniListBrowse.countries(mal: List<Int>): Map<Int, String> {
    if (mal.isEmpty()) return emptyMap()
    val data = quietly {
        ask(
            "query (\$ids: [Int]) { Page(perPage: 50) { media(idMal_in: \$ids, type: ANIME) { idMal countryOfOrigin } } }",
            JsonObject(mapOf("ids" to JsonArray(mal.take(50).map { JsonPrimitive(it) }))),
        )
    }
    return data?.obj("Page")?.arr("media").orEmpty().mapNotNull { m ->
        val o = m.obj() ?: return@mapNotNull null
        val id = o.int("idMal") ?: return@mapNotNull null
        o.str("countryOfOrigin")?.let { id to it }
    }.toMap()
}

/** What AniList's viewers recommend after the profile's own list, by how many say so. */
suspend fun AniListBrowse.recommended(after: List<Int>, not: Set<Int>): List<AniListBrowse.Media> {
    if (after.isEmpty()) return emptyList()
    val data = ask(
        "query (\$ids: [Int]) { Page(perPage: 50) { media(id_in: \$ids, type: ANIME) { id recommendations(sort: RATING_DESC, perPage: 6) { nodes { rating mediaRecommendation { ${AniListBrowse.FIELDS} } } } } } }",
        JsonObject(mapOf("ids" to JsonArray(after.take(40).map { JsonPrimitive(it) }))),
    )
    val media = LinkedHashMap<Int, AniListBrowse.Media>()
    val weight = HashMap<Int, Int>()
    for (m in data.obj("Page")?.arr("media").orEmpty()) {
        for (n in m.obj()?.obj("recommendations")?.arr("nodes").orEmpty()) {
            val o = n.obj() ?: continue
            val r = o.obj("mediaRecommendation") ?: continue
            val id = r.int("id") ?: continue
            if (id in not) continue
            val read = AniListBrowse.Media.read(r, naming) ?: continue
            media.putIfAbsent(id, read)
            weight[id] = (weight[id] ?: 0) + maxOf(0, o.int("rating") ?: 0) + 1
        }
    }
    return media.entries.sortedByDescending { weight[it.key] }.map { it.value }
}
