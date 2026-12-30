package app.harbor.core.browse

import app.harbor.tv.Meta
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import java.util.Locale
import kotlin.math.floor

/* Discover's fourteen rows: what is asked changes with the day, the pages with it, and a row shown in
   the last ten days gives way to one that wasn't. */

data class DailyRow(
    val key: String,
    val title: String,
    val kicker: String? = null,
    val kind: String = "movie",
    val source: Source = Source.DISCOVER,
    val params: Map<String, String> = emptyMap(),
    /** The first page asked: the rows that don't have to lead with the best start anywhere in the first three. */
    val firstPage: Int = 1,
) {
    enum class Source { DISCOVER, TRENDING, AWARDS }

    /** What is asked when the row comes back short. */
    val relaxed: Map<String, String>
        get() {
            if (source == Source.TRENDING) return params
            val p = params.toMutableMap()
            p["vote_count.gte"]?.toDoubleOrNull()?.let { p["vote_count.gte"] = maxOf(20, floor(it * 0.6 + 0.5).toInt()).toString() }
            p["vote_average.gte"]?.toDoubleOrNull()?.let { p["vote_average.gte"] = String.format(Locale.ROOT, "%.1f", it - 0.4) }
            return p
        }
}

object DailyRows {
    const val count = 14
    private const val DAYS_KEPT = 10
    private const val LAMBDA = 0.85

    /** Every row the day offers, before the order is made. */
    fun candidates(day: Int, since: String, recent: String, today: String, options: BrowseOptions, taste: Taste): List<DailyRow> {
        val base = day.toUInt()
        fun mix(salt: UInt) = Chance.mixSeed(base, salt)
        fun genres(seed: UInt, n: Int) = Chance.weighted(Genres.movie, n, Chance.Numbers(seed, "genre")) { 1 + LAMBDA * Taste.share(taste.genres, it.name) }
        fun decades(seed: UInt, n: Int) =
            Chance.weighted(Genres.decades, n, Chance.Numbers(seed, "decade")) { 1 + LAMBDA * Taste.share(taste.decades, it.from.take(4) + "s") }
        fun languages(seed: UInt, n: Int) = Chance.weighted(Genres.languages, n, Chance.Numbers(seed, "lang")) { 1 + LAMBDA * Taste.share(taste.languages, it.code) }
        fun atLeast(score: String, votes: Int, more: Map<String, String>, by: String = "vote_average.desc") =
            mapOf("vote_average.gte" to score, "vote_count.gte" to votes.toString(), "sort_by" to by) + more
        val long = "with_runtime.gte" to "70"
        val out = mutableListOf<DailyRow>()
        for (g in genres(base, 3)) out.add(DailyRow("top_genre:${g.name}", "Top Rated ${g.name}", params = atLeast("6.8", 300, mapOf("with_genres" to "${g.id}", long))))
        for (g in genres(mix(2u), 2)) out.add(
            DailyRow("fresh_genre:${g.name}", "New in ${g.name}", params = atLeast("6.3", 80, mapOf("with_genres" to "${g.id}", long, "primary_release_date.gte" to since), "popularity.desc")),
        )
        if (!taste.isEmpty) {
            val four = genres(mix(4u), 4)
            for ((a, b) in listOf(four[0] to four[1], four[2] to four[3])) out.add(
                DailyRow("genre_blend:${a.name}_${b.name}", "${a.name} + ${b.name}", params = atLeast("6.6", 200, mapOf("with_genres" to "${a.id},${b.id}", long))),
            )
        }
        for (d in decades(base, 2)) out.add(
            DailyRow(
                "hidden_gem_decade:${d.label}", "Hidden Gems from the ${d.label}", "Quietly great, ${d.label}",
                params = atLeast("7.2", 200, mapOf("primary_release_date.gte" to d.from, "primary_release_date.lte" to d.to, "vote_count.lte" to "3000", long)),
            ),
        )
        for (d in decades(mix(7u), 1)) out.add(
            DailyRow("best_decade:${d.label}", "Best of the ${d.label}", params = atLeast("7.5", 800, mapOf("primary_release_date.gte" to d.from, "primary_release_date.lte" to d.to))),
        )
        for (l in languages(base, 1)) out.add(DailyRow("language:${l.code}", l.label, "Top rated abroad", params = atLeast("7.0", 150, mapOf("with_original_language" to l.code))))
        for (l in languages(mix(11u), 2).filter { it.country != null }.take(1)) out.add(
            DailyRow("country:${l.country}", "${l.adjective} Films", "From the region", params = atLeast("7.0", 120, mapOf("with_origin_country" to l.country!!))),
        )
        for (g in genres(mix(3u), 1)) out.add(
            DailyRow("runtime_short:${g.name}", "A Short Tonight: ${g.name} Under 90", params = atLeast("7.0", 250, mapOf("with_runtime.lte" to "90", long, "with_genres" to "${g.id}"))),
        )
        val usedTv = HashSet<Int>()
        for (g in genres(mix(5u), 6)) {
            if (usedTv.size >= 3) continue
            val tv = Genres.movieToTv[g.id] ?: continue
            if (!usedTv.add(tv)) continue
            out.add(
                if (usedTv.size == 2) DailyRow(
                    "tv_genre:new:${g.name}", "New ${g.name} Series", "Fresh on TV", "tv",
                    params = atLeast("6.8", 60, mapOf("with_genres" to "$tv", "first_air_date.gte" to since), "popularity.desc"),
                ) else DailyRow(
                    "tv_genre:top:${g.name}", "Top Rated ${g.name} Series", "Critically acclaimed TV", "tv",
                    params = atLeast("7.5", 200, mapOf("with_genres" to "$tv")),
                ),
            )
        }
        val mine = StreamingService.all.filter { it.key in options.services }
        Chance.weighted(mine, 1, Chance.Numbers(base, "provider")) { 1.0 }.firstOrNull()?.let { s ->
            val p = mutableMapOf("with_watch_providers" to s.ids, "watch_region" to options.region, "vote_count.gte" to "80", "sort_by" to "popularity.desc")
            genres(mix(13u), 1).firstOrNull()?.let { p["with_genres"] = it.id.toString() }
            out.add(DailyRow("provider:${s.key}", "On ${s.name}, picked for you", params = p))
        }
        for (id in taste.makers(2)) out.add(
            DailyRow(
                "person_director:$id", taste.names[id]?.let { "More from $it" } ?: "More from a Favorite Director", "A name you keep watching",
                params = atLeast("6.5", 200, mapOf("with_people" to "$id")),
            ),
        )
        for (id in taste.players(2)) out.add(
            DailyRow(
                "person_cast:$id", taste.names[id]?.let { "Starring $it" } ?: "Starring a Favorite", "An actor you keep watching",
                params = atLeast("6.5", 250, mapOf("with_cast" to "$id"), "popularity.desc"),
            ),
        )
        for (id in taste.themes(2)) out.add(
            DailyRow("keyword:$id", "More stories like these", "Themes you keep returning to", params = atLeast("6.6", 200, mapOf("with_keywords" to "$id", long))),
        )
        out += listOf(
            DailyRow("trending:_", "Trending This Week", "What people are watching", source = DailyRow.Source.TRENDING),
            DailyRow("award_winning:_", "Award Winning", "Best Picture winners", source = DailyRow.Source.AWARDS),
            DailyRow("critically_loved:_", "Top Rated", "Critically acclaimed, all time", params = atLeast("8.0", 1000, mapOf(long))),
            DailyRow("hidden_gems_anchor:_", "Highly Rated, Quietly Loved", "High score, low fanfare", params = atLeast("7.2", 300, mapOf("vote_count.lte" to "3500", long))),
            DailyRow("cult:_", "Cult Classics", "Beloved, slightly forgotten", params = atLeast("7.4", 300, mapOf("primary_release_date.lte" to "1999-12-31", "vote_count.lte" to "5000"))),
            DailyRow("animated:_", "Animated, For Grown-Ups", "Beyond the kids' shelf", params = atLeast("7.4", 500, mapOf("with_genres" to "16"))),
            DailyRow("documentaries:_", "Documentaries Worth Your Night", "Highly rated, real life", params = atLeast("7.5", 200, mapOf("with_genres" to "99"))),
            DailyRow(
                "recently_released:_", "Recently Released", "Last 90 days",
                params = mapOf("primary_release_date.gte" to recent, "primary_release_date.lte" to today, "vote_count.gte" to "50", long, "sort_by" to "popularity.desc"),
            ),
        )
        return out.distinctBy { it.key }.map { r ->
            if (r.key in listOf("trending:_", "critically_loved:_", "award_winning:_")) r
            else r.copy(firstPage = 1 + Chance.Numbers(base, r.key).index(3))
        }
    }

    /** Trending, top rated and the prizes first, one of three to close, and between them the day's draw, rows not shown lately before the rest. */
    fun ordered(rows: List<DailyRow>, day: Int, lately: Set<String>): List<DailyRow> {
        val base = day.toUInt()
        val closing = listOf("documentaries", "hidden_gems_anchor", "cult")[Chance.Numbers(Chance.mixSeed(base, 90001u)).index(3)] + ":_"
        val lead = listOf("trending:_", "critically_loved:_", "award_winning:_").mapNotNull { k -> rows.firstOrNull { it.key == k } }
        val last = rows.filter { it.key == closing }
        val pinned = (lead + last).map { it.key }.toSet()
        val middle = rows.filter { it.key !in pinned }
        val draw = Chance.Numbers(Chance.mixSeed(base, 90007u))
        val body = draw.shuffled(middle.filter { it.key !in lately }) + draw.shuffled(middle.filter { it.key in lately })
        return lead + body.take(maxOf(0, count - pinned.size) + 2) + last
    }

    /** The day's rows, noted so the next days bring others: `[{ "day": 20444, "keys": [...] }]`. */
    fun today(clock: BrowseClock, options: BrowseOptions, taste: Taste, store: KeyStore, profile: String): List<DailyRow> {
        val day = clock.dayIndex
        val key = "discover.rows.$profile"
        val kept = store.string(key)?.let { Answer(200, it).json.arr() }.orEmpty().mapNotNull { it.obj() }.takeLast(DAYS_KEPT)
        val lately = kept.filter { it.int("day") != day }.flatMap { it.strings("keys").orEmpty() }.toSet()
        val rows = ordered(candidates(day, clock.utcDate(-540), clock.utcDate(-90), clock.utcDate(), options, taste), day, lately)
        val mine = JsonObject(mapOf("day" to JsonPrimitive(day), "keys" to JsonArray(rows.map { JsonPrimitive(it.key) })))
        store.set(key, JsonArray((kept.filter { it.int("day") != day } + mine).takeLast(DAYS_KEPT)).toString())
        return rows
    }

    /** The day's rows as a page's: each fetched as [page] does. */
    fun specs(rows: List<DailyRow>, tmdb: TmdbBrowse, taste: Taste, seen: SeenTitles): List<RowSpec> =
        rows.map { r -> RowSpec(r.key, r.title, kicker = r.kicker) { page(r, it, tmdb, taste, seen) } }

    /** Watched titles last, and a short page asked again less strictly. */
    suspend fun page(r: DailyRow, page: Int, tmdb: TmdbBrowse, taste: Taste, seen: SeenTitles): List<Meta> {
        suspend fun ask(params: Map<String, String>): List<BrowseTitle> {
            val n = r.firstPage + page - 1
            return if (r.source == DailyRow.Source.TRENDING) tmdb.trending(r.kind, n) else tmdb.discover(r.kind, params, n)
        }
        fun freshFirst(list: List<Meta>): List<Meta> {
            val kept = list.filter { it.id !in seen.refused }
            return kept.filterNot { seen.has(it) } + kept.filter { seen.has(it) }
        }
        if (r.source == DailyRow.Source.AWARDS) return freshFirst(AwardWinners.films.page(page))
        val options = tmdb.options
        val first = r.params.toMutableMap()
        if (options.localeBias && r.kind == "movie" && "with_original_language" !in first && "with_origin_country" !in first) first["region"] = options.region
        var titles = ask(first)
        if (titles.cards().size < 8 && r.source == DailyRow.Source.DISCOVER) {
            val ids = titles.mapTo(HashSet()) { it.number }
            val more = try {
                ask(r.relaxed)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                emptyList()
            }
            titles = titles + more.filter { ids.add(it.number) }
        }
        return freshFirst(ranked(titles, taste, options).cards())
    }

    /** Titles in the profile's languages first, then by what it likes. */
    fun ranked(titles: List<BrowseTitle>, taste: Taste, options: BrowseOptions): List<BrowseTitle> {
        fun strongest(m: Map<String, Double>) = m.values.maxOfOrNull { kotlin.math.abs(it) }?.takeIf { it > 0 } ?: 1.0
        val genreMost = strongest(taste.genres)
        val decadeMost = strongest(taste.decades)
        val codes = options.languages
        fun score(t: BrowseTitle): Double {
            var s = 0.0
            val l = t.language
            if (options.localeBias && codes.isNotEmpty() && l != null && l !in codes) s -= 3 * (1 - Taste.share(taste.languages, l))
            for (g in t.meta.genres) s += (taste.genres[g] ?: 0.0) / genreMost * 4
            t.meta.year?.let { s += (taste.decades["${it / 10 * 10}s"] ?: 0.0) / decadeMost * 1.5 }
            return s
        }
        return titles.map { it to score(it) }.sortedByDescending { it.second }.map { it.first }
    }

    /**
     * Discover's big picture: what is on the profile's services, trending, best rated and acclaimed, by
     * quality and place in its list with a little of the day's chance, and never four of one genre in
     * a row. `title` is a film by its IMDb id. Needs a TMDB key.
     */
    suspend fun featured(
        tmdb: TmdbBrowse, taste: Taste, seen: SeenTitles, pool: FeaturedPool, title: suspend (imdb: String, type: String) -> BrowseTitle?,
    ): List<Meta> {
        class Lane(val base: Double, val trust: Double, val strict: Boolean = true, val ask: suspend () -> List<BrowseTitle>)
        val options = tmdb.options
        val lanes = mutableListOf<Lane>()
        for (s in StreamingService.all.filter { it.key in options.services }.take(6)) {
            val p = mapOf(
                "with_watch_providers" to s.ids, "watch_region" to options.region, "with_watch_monetization_types" to "flatrate",
                "vote_count.gte" to "300", "sort_by" to "popularity.desc",
            )
            for (kind in listOf("movie", "tv")) lanes.add(Lane(1.0, 6.0, false) { tmdb.discover(kind, p).take(8) })
        }
        lanes += listOf(
            Lane(0.9, 10.0) { tmdb.movies("top_rated") }, Lane(0.9, 10.0) { tmdb.movies("top_rated", page = 2) },
            Lane(0.9, 10.0) { tmdb.shows("top_rated") },
            Lane(0.95, 6.0) { tmdb.trending("movie") }, Lane(0.95, 6.0) { tmdb.trending("tv") },
            Lane(0.85, 12.0, false) { tmdb.discover("movie", mapOf("vote_average.gte" to "8.0", "vote_count.gte" to "3000", "sort_by" to "vote_count.desc")) },
        )
        // The prize winners, asked by their ids as a poster row has no wide picture of them.
        val winners = AwardWinners.films.page(1).take(8).map { it.id }
        lanes.add(Lane(0.85, 12.0, false) { coroutineScope { winners.map { async { attempt { title(it, "movie") } } }.awaitAll().filterNotNull() } })
        val liked = taste.genres.entries.sortedWith(compareByDescending<Map.Entry<String, Double>> { it.value }.thenBy { it.key }).take(6)
            .filter { it.value > 0 }
            .mapNotNull { Genres.movieId(it.key) ?: mapOf("Action & Adventure" to 28, "Sci-Fi & Fantasy" to 878)[it.key] }
        val picked = liked.distinct().take(3)
        if (picked.isNotEmpty()) lanes.add(
            Lane(0.7, 5.0) {
                picked.flatMap { tmdb.discover("movie", mapOf("with_genres" to "$it", "vote_average.gte" to "6.8", "vote_count.gte" to "600", "sort_by" to "popularity.desc")) }
            },
        )
        val lists = coroutineScope { lanes.map { l -> async { attempt { l.ask() }.orEmpty() } }.awaitAll() }
        val day = tmdb.clock.dayIndex.toUInt()
        val best = LinkedHashMap<String, Pair<Meta, Double>>()
        // What was watched is left out as the choice is made, which it can be again.
        for ((lane, list) in lanes.zip(lists)) {
            list.forEachIndexed { i, t ->
                if (t.meta.background == null || t.meta.poster == null || t.adult) return@forEachIndexed
                if (lane.strict && t.score > 0 && t.score < 6.8) return@forEachIndexed
                val quality = if (t.score > 0) (t.score / 10 * lane.trust + 0.62 * 8) / (lane.trust + 8) else 0.5
                val chance = Chance.Numbers(Chance.mixSeed(Chance.hash(t.meta.id), day))
                val score = 2 * quality + 1.2 * lane.base / (1 + i) + chance.next() * 0.2
                val had = best[t.meta.id]
                if (had == null || had.second < score) best[t.meta.id] = t.meta to score
            }
        }
        pool.fill(best.values.toList())
        return pool.choose(taste, seen)
    }

    private suspend fun <T> attempt(block: suspend () -> T): T? = try {
        block()
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        null
    }
}

/** What Discover's big picture is chosen from, so that a film just watched can leave it without asking for anything again. */
class FeaturedPool {
    @Volatile private var items: List<Pair<Meta, Double>> = emptyList()

    fun fill(list: List<Pair<Meta, Double>>) {
        items = list.toList()
    }

    val isEmpty: Boolean get() = items.isEmpty()

    /** The best by what they are worth and how much the profile likes their kind. */
    fun choose(taste: Taste, seen: SeenTitles, count: Int = 10): List<Meta> {
        val left = items.filter { !seen.has(it.first) && it.first.id !in seen.refused }
            .map { it.first to it.second + 6 * minOf(1.0, taste.score(it.first) / 4) }
            .sortedByDescending { it.second }.map { it.first }.toMutableList()
        val out = mutableListOf<Meta>()
        while (out.size < count && left.isNotEmpty()) {
            val run = out.takeLast(3).map { it.genres.firstOrNull() }
            val same = run.size == 3 && run.toSet().size == 1
            out.add(left.removeAt(if (same) left.indexOfFirst { it.genres.firstOrNull() != run[0] }.coerceAtLeast(0) else 0))
        }
        return out
    }
}
