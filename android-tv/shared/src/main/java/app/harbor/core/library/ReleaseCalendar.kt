package app.harbor.core.library

import app.harbor.core.base.readJson
import app.harbor.core.base.tr
import app.harbor.core.base.trKey
import app.harbor.tv.HttpError
import app.harbor.tv.Meta
import app.harbor.tv.Net
import app.harbor.tv.TitleService
import java.io.IOException
import java.util.concurrent.atomic.AtomicInteger
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withPermit
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

data class SeasonNumber(val season: Int, val episode: Int)

/** A film or an episode on the day it comes out (calendar-core.ts `CalendarItem`). */
data class Release(
    /** The title, as its page is opened with. */
    val title: Meta,
    val episode: SeasonNumber? = null,
    val episodeTitle: String? = null,
    /** The day here: "2026-12-22". */
    val date: String,
    /** The very moment, where that is known. */
    val at: Long? = null,
    val isAnime: Boolean = false,
    /** The show itself is new. */
    val premiere: Boolean = false,
    /** Its number counts on through the seasons, so only "E5" is said. */
    val plainNumber: Boolean = false,
    /** What the episode itself is given, out of ten. */
    val vote: Double? = null,
) {
    val id: String get() = title.id + (episode?.let { ":${it.season}:${it.episode}" } ?: if (premiere) ":premiere" else "")
    val isMovie: Boolean get() = title.type == "movie"
    val score: Double? get() = (vote ?: title.imdbRating?.toDoubleOrNull())?.takeIf { it > 0 }
    /** "S02E03", "E05". */
    val number: String? get() = episode?.let { if (plainNumber) "E${pad(it.episode, 2)}" else "S${pad(it.season, 2)}E${pad(it.episode, 2)}" }
    /** "Show S02E03: Its name", as the Mac has it on a day. */
    val label: String get() = listOfNotNull(title.name, number).joinToString(" ") + (episodeTitle?.let { ": $it" } ?: "") + (if (premiere) " (premiere)" else "")
}

/** Where the calendar's releases come from (`calendarSource`, source-switcher.tsx). */
enum class CalendarSource(val raw: String, private val key: String) {
    library("library", trKey("My library")), all("all", trKey("All upcoming")), trakt("trakt", trKey("My Trakt")),
    anticipated("anticipated", trKey("Trakt anticipated")), simkl("simkl", trKey("My Simkl")), premieres("simkl-anticipated", trKey("Simkl premieres")),
    anime("anime", trKey("Anime")), custom("custom", trKey("Custom"));

    val label: String get() = tr(key)

    companion object {
        fun from(settings: JsonObject?) = settings?.get("calendarSource").jText().let { raw -> entries.firstOrNull { it.raw == raw } ?: library }
    }
}

/** What of a month is shown. */
class ReleaseFilter(val kind: Kind = Kind.all, onlySaved: List<LibraryEntry>? = null) {
    enum class Kind { all, movie, tv, anime }

    private val names: Set<String>? = onlySaved?.map { key(it.item.name, it.isMovie) }?.toSet()

    operator fun invoke(list: List<Release>): List<Release> = list.filter { r ->
        val fits = when (kind) {
            Kind.all -> true
            Kind.movie -> r.isMovie && !r.isAnime
            Kind.tv -> !r.isMovie && !r.isAnime
            Kind.anime -> r.isAnime
        }
        fits && (names?.contains(key(r.title.name, r.isMovie)) ?: true)
    }

    private fun key(name: String, movie: Boolean) =
        name.lowercase().filter { it !in "’‘“”'\"`" }.replace(Regex("[^a-z0-9]+"), " ").trim() + if (movie) "::movie" else "::tv"
}

/** A month as the page draws it: six weeks from a Sunday or a Monday, each day with what comes out. */
class ReleaseMonth(year: Int, month: Int, releases: List<Release>, mondayFirst: Boolean = false, clock: BrowseClock = BrowseClock()) {
    data class Day(val date: String, val day: Int, val inMonth: Boolean, val isToday: Boolean, val releases: List<Release>) { val id: String get() = date }

    private val first = java.time.LocalDate.of(year, 1, 1).plusMonths(month - 1L)
    val year: Int = first.year
    /** 1...12 */
    val month: Int = first.monthValue
    val days: List<Day>

    init {
        val lead = first.dayOfWeek.value - if (mondayFirst) 1 else 0
        val by = releases.groupBy { it.date }
        val today = clock.today
        val start = first.minusDays(Math.floorMod(lead, 7).toLong())
        days = (0 until 42).map { i ->
            val d = start.plusDays(i.toLong())
            val date = d.toString()
            Day(date, d.dayOfMonth, d.monthValue == this.month, date == today, by[date].orEmpty())
        }
    }

    /** The days that have something, for a list; from today on with `upcoming`. */
    fun busy(upcoming: Boolean = false): List<Day> {
        val today = days.firstOrNull { it.isToday }?.date
        return days.filter { it.inMonth && it.releases.isNotEmpty() && !(upcoming && today != null && it.date < today) }
    }
}

/**
 * The day a release falls on here, and its moment where the time of day is known (calendar-time.ts).
 * `days`: whoever wrote it puts a day down as midnight in Greenwich, which is the same day everywhere.
 */
fun BrowseClock.release(text: String?, days: Boolean = false): Pair<String, Long?>? {
    val t = text?.takeIf { it.isNotBlank() } ?: return null
    if ('T' in t && !(days && "T00:00:00" in t)) isoInstant(t)?.let { return wall(it).date to it }
    val date = t.take(10)
    return if (isDay(date)) date to null else null
}

/** The custom calendar's choices (`customCalendar`). */
data class CustomCalendar(
    val people: List<Int> = emptyList(),
    val movieGenres: List<Int> = emptyList(),
    val showGenres: List<Int> = emptyList(),
    /** Any one of the genres will do; the calendar page means all of them at once. */
    val anyGenre: Boolean = false,
    val services: List<Int> = emptyList(),
    val countries: List<String> = emptyList(),
    val movies: Boolean = true,
    val shows: Boolean = true,
    val anime: Boolean = true,
    val traktWatchlist: Boolean = false,
    val traktAnticipated: Boolean = false,
) {
    companion object {
        fun from(settings: JsonObject?): CustomCalendar {
            val c = settings?.get("customCalendar").jObj() ?: return CustomCalendar()
            fun ids(k: String, keep: (JsonElement) -> Boolean = { true }) = c[k].jList().filter(keep).mapNotNull { it.jAt("id").jInt() }
            val kinds = c["mediaTypes"]
            return CustomCalendar(
                people = ids("trackedPeople"),
                movieGenres = ids("genres") { it.jAt("mediaType").jText() == "movie" },
                showGenres = ids("genres") { it.jAt("mediaType").jText() == "tv" },
                services = ids("watchProviders"),
                countries = c["originCountries"].jStrings() ?: emptyList(),
                movies = kinds.jAt("movie").jBool() != false, shows = kinds.jAt("tv").jBool() != false, anime = kinds.jAt("anime").jBool() != false,
                traktWatchlist = c["includeTraktWatchlist"].jBool() ?: false, traktAnticipated = c["includeTraktAnticipated"].jBool() ?: false,
            )
        }
    }
}

/** What the calendar needs to know of the profile's browsing. */
data class CalendarOptions(val tmdbKey: String? = null, val region: String = "", val language: String = "en", val hideAnime: Boolean = false)

/** The Calendar page: what comes out in a month, from the library or a wider list, on this viewer's own days. */
class ReleaseCalendar(
    private val options: CalendarOptions,
    private val custom: CustomCalendar,
    private val trackers: TrackerCalendar,
    private val clock: BrowseClock = BrowseClock(),
    private val fetch: suspend (String) -> String = Net::get,
    private val post: suspend (String, String) -> String = Net::post,
    private val allowed: suspend (id: String, type: String) -> Boolean = { _, _ -> true },
    private val titles: TitleService = TitleService.shared,
) {
    /** A saved title whose dates are looked up. `temp`: only watched, never put in the library. */
    data class Saved(val id: String, val movie: Boolean, val name: String, val mtime: Long, val temp: Boolean) {
        companion object {
            /** An anime started from its own id is in no Stremio library, so the history counts too. */
            fun of(saved: List<LibraryEntry>, history: List<LibraryEntry>): List<Saved> =
                (saved + history.filter { !it.item.removed }).map { Saved(it.id, it.isMovie, it.item.name, it.date ?: 0L, it.item.temp) }
        }
    }

    data class Show(
        val name: String,
        val poster: String?,
        val isAnime: Boolean,
        val episodes: List<Episode>,
        /** The ids of the same show elsewhere, as an anime's own database gives them. */
        val also: Set<String> = emptySet(),
    ) {
        data class Episode(val number: SeasonNumber, val name: String?, val date: String, val at: Long? = null, val still: String? = null, val overview: String? = null, val vote: Double? = null)
    }

    private val anizip = Semaphore(4)
    private val gate = Semaphore(6)
    private val series = java.util.concurrent.ConcurrentHashMap<String, Pair<Long, Show?>>()
    private val films = java.util.concurrent.ConcurrentHashMap<String, Pair<Long, Release?>>()

    private val hasKey get() = !options.tmdbKey.isNullOrBlank()

    /** A month's releases (`month` 1...12), by date. Throws where nothing could be asked. */
    suspend fun month(
        year: Int, month: Int, source: CalendarSource, saved: List<LibraryEntry> = emptyList(), history: List<LibraryEntry> = emptyList(),
        dubbed: Boolean = false, progress: suspend (List<Release>) -> Unit = {},
    ): List<Release> {
        val prefix = "${pad(year, 4)}-${pad(month, 2)}-"
        suspend fun fit(list: List<Release>): List<Release> {
            val seen = HashSet<String>()
            val once = source == CalendarSource.library || source == CalendarSource.simkl
            return list.filter { it.date.startsWith(prefix) && !(options.hideAnime && it.isAnime) }
                .filter { once || seen.add(it.id) }
                .filter { allowed(it.title.id, it.title.type) }
                .sortedBy { it.date }
        }
        val list = when (source) {
            CalendarSource.library -> saved(Saved.of(saved, history) + trackers.traktWatchlist(), prefix) { progress(fit(it)) }
            CalendarSource.simkl -> saved(trackers.simklLists(), prefix) { progress(fit(it)) }
            CalendarSource.all -> everything(year, month).filter { !it.isAnime }
            CalendarSource.custom -> chosen(year, month)
            CalendarSource.trakt -> trackers.traktCalendar(year, month)
            CalendarSource.anticipated -> trackers.anticipated(prefix)
            CalendarSource.premieres -> trackers.premieres(year, month)
            CalendarSource.anime -> if (dubbed) dubs() else airing(year, month)
        }
        return fit(list)
    }

    // The library (calendar-library.ts)

    private suspend fun saved(all: List<Saved>, prefix: String, progress: suspend (List<Release>) -> Unit): List<Release> {
        val by = LinkedHashMap<String, Saved>()
        for (s in all.filter { it.id.isNotEmpty() }) {
            val had = by[s.id]
            by[s.id] = if (had == null) s else had.copy(temp = had.temp && s.temp, mtime = maxOf(had.mtime, s.mtime), name = had.name.ifEmpty { s.name })
        }
        val sorted = by.values.sortedWith(compareBy<Saved> { it.temp }.thenByDescending { it.mtime })
        val shows = sorted.filter { !it.movie }.take(MOST)
        val movies = sorted.filter { it.movie }.take(MOST)
        val missed = AtomicInteger()
        val foundShows = arrayOfNulls<Show>(shows.size)
        val foundFilms = arrayOfNulls<Release>(movies.size)
        val asks: List<suspend () -> Unit> = shows.indices.map { i -> suspend { foundShows[i] = show(shows[i].id) { missed.incrementAndGet() } } } +
            movies.indices.map { i -> suspend { foundFilms[i] = film(movies[i]) { missed.incrementAndGet() } } }
        var landed = 0
        for (batch in asks.chunked(6)) {
            coroutineScope { batch.map { async { it() } }.awaitAll() }
            landed += batch.size
            if (landed < asks.size) progress(releases(shows.zip(foundShows.toList()), foundFilms.toList(), prefix))
        }
        // Not one could be asked: that isn't a month without releases.
        if (asks.isNotEmpty() && missed.get() == asks.size) throw IOException("no title could be read")
        return releases(shows.zip(foundShows.toList()), foundFilms.toList(), prefix)
    }

    /** A month back and a year on: what is looked up once serves the months around. */
    private fun near(date: String): Boolean {
        val d = date.take(10)
        return isDay(d) && d >= clock.utcDate(-31) && d <= clock.utcDate(400)
    }

    private suspend fun show(id: String, missed: () -> Unit): Show? {
        series[id]?.let { if (clock.now() - it.first < KEPT_FOR) return it.second }
        return attempt { gate.withPermit { lookUp(id) } }.also { if (it == null) missed() }?.also { series[id] = clock.now() to it.value }?.value
    }

    private class Answer<T>(val value: T)
    private suspend fun <T> attempt(ask: suspend () -> T): Answer<T>? =
        try { Answer(ask()) } catch (e: CancellationException) { throw e } catch (_: Exception) { null }

    private suspend fun json(url: String): JsonElement = readJson(fetch(url))

    /** Nil for a 404: there is no such thing. */
    private suspend fun jsonOrNone(url: String): JsonElement? =
        try { json(url) } catch (e: HttpError) { if (e.code == 404) null else throw e }

    private suspend fun tmdb(path: String, params: Map<String, String> = emptyMap()): JsonElement {
        val query = params.entries.joinToString("") { "&${it.key}=${queryPart(it.value)}" }
        return json("https://api.themoviedb.org/3/$path?api_key=${options.tmdbKey}$query")
    }

    private fun tmdbNumber(id: String, kind: String): String? = Regex("^tmdb:(?:$kind:)?(\\d+)$").find(id)?.groupValues?.get(1)

    private suspend fun lookUp(id: String): Show? {
        if (listOf("kitsu:", "mal:", "anilist:").any { id.startsWith(it) }) return anime(id)
        val imdb = if (id.startsWith("tt")) id.substringBefore(':') else null
        var failure: Exception? = null
        if (imdb != null) {
            try { cinemetaShow(imdb)?.let { return it } } catch (e: CancellationException) { throw e } catch (e: Exception) { failure = e }
        }
        if (hasKey) {
            val tv = tmdbNumber(id, "tv") ?: imdb?.let { tmdb("find/$it", mapOf("external_source" to "imdb_id")).jAt("tv_results").jList().firstOrNull().jAt("id").jText() }
            if (tv != null) return tmdbShow(tv)
        } else if (imdb != null) return tvmaze(imdb)
        failure?.let { throw it }
        return null
    }

    private suspend fun anime(id: String): Show? {
        val parts = id.split(':')
        val n = parts.getOrNull(1)?.toIntOrNull() ?: return null
        val o = anizip.withPermit { jsonOrNone("https://api.ani.zip/mappings?${parts[0]}_id=$n") }?.jObj() ?: return null
        val ids = o["mappings"]
        val tmdbId = ids.jAt("themoviedb_id").jInt()
        val also = buildSet {
            ids.jAt("imdb_id").jFull()?.let { add(it) }
            tmdbId?.let { add("tmdb:tv:$it") }
            add(id)
        }
        val episodes = o["episodes"].jObj().orEmpty().mapNotNull { (key, e) ->
            val whenOut = clock.release(e.jAt("airDateUtc").jFull() ?: e.jAt("airDate").jFull() ?: e.jAt("airdate").jFull()) ?: return@mapNotNull null
            if (!near(whenOut.first)) return@mapNotNull null
            val names = e.jAt("title").jObj() ?: e.jAt("titles").jObj()
            Show.Episode(
                SeasonNumber(e.jAt("seasonNumber").jInt() ?: 1, e.jAt("episodeNumber").jInt() ?: key.toIntOrNull() ?: 0),
                names?.get("en").jFull() ?: names?.get("x-jat").jFull() ?: names?.get("ja").jFull(),
                whenOut.first, whenOut.second, e.jAt("image").jFull(), e.jAt("overview").jFull(),
            )
        }
        // AniZip has only small stills; the show's own poster is TMDB's.
        val poster = if (hasKey && tmdbId != null) attempt { tmdb("tv/$tmdbId") }?.value.jAt("poster_path").jFull()?.let { imageUrl(it, "w342") } else null
        val titles = o["titles"]
        return Show(titles.jAt("en").jFull() ?: titles.jAt("x-jat").jFull() ?: "", poster, true, episodes, also)
    }

    /** A title's own document, whole; null when nobody has one. */
    private suspend fun whole(type: String, id: String): JsonObject? =
        titles.ask("meta/$type/$id.json") { jsonOrNone(it).jObj() }.jAt("meta").jObj()?.takeIf { it["name"].jFull() != null }

    private suspend fun cinemetaShow(imdb: String): Show? {
        val m = whole("series", imdb) ?: return null
        val episodes = m["videos"].jList().mapNotNull { v ->
            val whenOut = clock.release(v.jAt("released").jFull() ?: v.jAt("firstAired").jFull(), days = true) ?: return@mapNotNull null
            val n = v.jAt("episode").jInt() ?: v.jAt("number").jInt() ?: return@mapNotNull null
            if (!near(whenOut.first)) return@mapNotNull null
            Show.Episode(SeasonNumber(v.jAt("season").jInt() ?: 0, n), v.jAt("name").jFull() ?: v.jAt("title").jFull(), whenOut.first, whenOut.second, v.jAt("thumbnail").jFull(), v.jAt("overview").jFull())
        }
        return if (episodes.isEmpty()) null else Show(m["name"].jFull().orEmpty(), m["poster"].jFull(), animated(m), episodes)
    }

    private fun animation(o: JsonElement) = o.jAt("genres").jList().any { it.jAt("id").jInt() == 16 }

    private suspend fun detail(path: String): JsonElement {
        val base = options.language.lowercase().substringBefore('-')
        return tmdb(path, mapOf("language" to base.ifEmpty { "en" }))
    }

    private suspend fun tmdbShow(id: String): Show {
        val o = detail("tv/$id")
        val seasons = sortedSetOf<Int>()
        for (k in listOf("next_episode_to_air", "last_episode_to_air")) o.jAt(k).jAt("season_number").jInt()?.let { seasons.add(it) }
        for (s in o.jAt("seasons").jList()) {
            val n = s.jAt("season_number").jInt()
            val d = s.jAt("air_date").jFull()
            if (n != null && d != null && near(d)) seasons.add(n)
        }
        val episodes = seasons.flatMap { season ->
            detail("tv/$id/season/$season").jAt("episodes").jList().mapNotNull { e ->
                val d = e.jAt("air_date").jFull()?.take(10) ?: return@mapNotNull null
                val n = e.jAt("episode_number").jInt() ?: return@mapNotNull null
                if (!near(d)) return@mapNotNull null
                Show.Episode(
                    SeasonNumber(e.jAt("season_number").jInt() ?: season, n), e.jAt("name").jFull(), d,
                    still = e.jAt("still_path").jFull()?.let { imageUrl(it, "w780") }, overview = e.jAt("overview").jFull(), vote = e.jAt("vote_average").jDouble(),
                )
            }
        }
        val name = o.jAt("name").jFull() ?: o.jAt("original_name").jFull() ?: ""
        return Show(name, o.jAt("poster_path").jFull()?.let { imageUrl(it, "w342") }, animation(o), episodes)
    }

    /** Without a TMDB key: TVmaze's list of the show. */
    private suspend fun tvmaze(imdb: String): Show? {
        suspend fun ask(path: String) = jsonOrNone("https://api.tvmaze.com/$path")
        fun image(o: JsonElement) = o.jAt("image").jAt("original").jFull() ?: o.jAt("image").jAt("medium").jFull()
        val show = ask("lookup/shows?imdb=${queryPart(imdb)}")?.jObj() ?: return null
        val id = show["id"].jInt() ?: return null
        val episodes = ask("shows/$id/episodes").jList().mapNotNull { e ->
            val d = e.jAt("airdate").jFull()?.take(10) ?: return@mapNotNull null
            if (!near(d)) return@mapNotNull null
            Show.Episode(SeasonNumber(e.jAt("season").jInt() ?: 0, e.jAt("number").jInt() ?: 0), e.jAt("name").jFull(), d, still = image(e), overview = e.jAt("summary").jFull()?.withoutTags)
        }
        return Show(show["name"].jFull().orEmpty(), image(show), (show["genres"].jStrings() ?: emptyList()).any { it.lowercase() == "anime" }, episodes)
    }

    private suspend fun film(s: Saved, missed: () -> Unit): Release? {
        films[s.id]?.let { if (clock.now() - it.first < KEPT_FOR) return it.second }
        return attempt { gate.withPermit { lookUpFilm(s) } }.also { if (it == null) missed() }?.also { films[s.id] = clock.now() to it.value }?.value
    }

    private suspend fun lookUpFilm(s: Saved): Release? {
        val imdb = if (s.id.startsWith("tt")) s.id.substringBefore(':') else null
        if (hasKey) {
            val id = tmdbNumber(s.id, "movie") ?: imdb?.let { tmdb("find/$it", mapOf("external_source" to "imdb_id")).jAt("movie_results").jList().firstOrNull().jAt("id").jText() }
            if (id != null) {
                val o = detail("movie/$id")
                val d = o.jAt("release_date").jFull()?.take(10) ?: return null
                if (!near(d)) return null
                val m = tmdbCard(o, "movie") ?: return null
                return Release(m.copy(id = s.id, imdb_id = imdb), date = d, isAnime = animation(o))
            }
        }
        if (imdb == null) return null
        val o = whole("movie", imdb) ?: return null
        val d = (o["releaseDate"].jFull() ?: o["released"].jFull())?.take(10) ?: return null
        if (!near(d)) return null
        val m = Meta(
            id = imdb, type = "movie", name = o["name"].jFull() ?: return null, poster = o["poster"].jFull(), background = o["background"].jFull(),
            description = o["description"].jFull(), releaseInfo = o["releaseInfo"].jFull() ?: o["year"].jFull(), imdbRating = o["imdbRating"].jFull(),
        )
        return Release(m.copy(id = s.id, imdb_id = imdb), date = d, isAnime = animated(o))
    }

    // TMDB's lists (calendar.ts)

    private fun range(year: Int, month: Int): Pair<String, String> {
        val first = java.time.LocalDate.of(year, month, 1)
        return first.toString() to first.withDayOfMonth(first.lengthOfMonth()).toString()
    }

    private fun params(kind: String, range: Pair<String, String>): MutableMap<String, String> {
        val date = if (kind == "movie") "primary_release_date" else "first_air_date"
        val p = mutableMapOf("sort_by" to "popularity.desc", "include_adult" to "false", "$date.gte" to range.first, "$date.lte" to range.second)
        if (kind == "movie") {
            p["with_runtime.gte"] = "30"
            if (options.region.isNotEmpty()) p["region"] = options.region
        }
        return p
    }

    private fun dated(e: JsonElement, kind: String): Release? {
        val d = e.jAt(if (kind == "movie") "release_date" else "first_air_date").jFull()?.take(10) ?: return null
        if (e.jAt("adult").jBool() == true) return null
        val japanese = e.jAt("original_language").jText() == "ja" || "JP" in (e.jAt("origin_country").jStrings() ?: emptyList())
        val anime = japanese && e.jAt("genre_ids").jList().any { it.jInt() == 16 }
        return Release(tmdbCard(e, kind) ?: return null, date = d, isAnime = anime)
    }

    private suspend fun listed(path: String, kind: String, params: Map<String, String>) =
        tmdb(path, params).jAt("results").jList().mapNotNull { dated(it, kind) }

    private suspend fun everything(year: Int, month: Int): List<Release> {
        check(hasKey) { "no TMDB key" }
        val r = range(year, month)
        fun discover(kind: String, page: Int): suspend () -> List<Release> = { listed("discover/$kind", kind, params(kind, r) + ("page" to "$page")) }
        return gathered(listOf(discover("movie", 1), discover("movie", 2), { listed("movie/upcoming", "movie", emptyMap()) }, discover("tv", 1), discover("tv", 2)))
    }

    private suspend fun chosen(year: Int, month: Int): List<Release> {
        check(hasKey) { "no TMDB key" }
        val r = range(year, month)
        val c = custom
        val asks = mutableListOf<suspend () -> List<Release>>()
        if (c.traktAnticipated) asks.add { trackers.anticipated(r.first.take(8)) }
        if (c.traktWatchlist && trackers.hasTrakt) asks.add { trackers.traktCalendar(year, month) }
        for (person in c.people) for (kind in listOf("movie", "tv")) asks.add {
            val o = tmdb("person/$person/${kind}_credits")
            (o.jAt("cast").jList() + o.jAt("crew").jList()).mapNotNull { dated(it, kind) }
        }
        for ((kind, genres, wanted) in listOf(Triple("movie", c.movieGenres, c.movies || c.anime), Triple("tv", c.showGenres, c.shows || c.anime))) {
            if (!wanted || (genres.isEmpty() && c.services.isEmpty() && c.countries.isEmpty())) continue
            val p = params(kind, r)
            if (genres.isNotEmpty()) p["with_genres"] = genres.joinToString(if (c.anyGenre) "|" else ",")
            if (c.services.isNotEmpty()) {
                p["with_watch_providers"] = c.services.joinToString("|")
                p["watch_region"] = options.region.ifBlank { "US" }
            }
            if (c.countries.isNotEmpty()) p["with_origin_country"] = c.countries.joinToString("|")
            asks.add { listed("discover/$kind", kind, p) }
        }
        return gathered(asks).filter { if (it.isAnime) c.anime else if (it.isMovie) c.movies else c.shows }
    }

    // Anime (anilist/airing.ts, calendar-sources.ts)

    private suspend fun airing(year: Int, month: Int): List<Release> {
        val query = "query (\$start: Int, \$end: Int, \$page: Int) { Page(page: \$page, perPage: 50) { airingSchedules(airingAt_greater: \$start, airingAt_lesser: \$end, sort: TIME) { airingAt episode media { id idMal type isAdult format title { romaji english } coverImage { extraLarge large } bannerImage averageScore description } } pageInfo { hasNextPage } } }"
        val from = clock.start(year, month, 1) / 1000
        val to = clock.start(year, month + 1, 1) / 1000
        val out = mutableListOf<Release>()
        // Three pages at a time: AniList stops one who asks for more at once.
        for (batch in (1..10).chunked(3)) {
            val pages = try {
                coroutineScope {
                    batch.map { page ->
                        async {
                            val body = buildJsonObject {
                                put("query", query)
                                put("variables", buildJsonObject { put("start", from); put("end", to); put("page", page) })
                            }
                            readJson(post("https://graphql.anilist.co", body.toString())).jAt("data").jAt("Page")
                        }
                    }.awaitAll()
                }
            } catch (e: CancellationException) { throw e } catch (e: Exception) { if (out.isEmpty()) throw e else break }
            for (p in pages) for (n in p.jAt("airingSchedules").jList()) {
                val m = n.jAt("media")
                if (m.jAt("type").jText() != "ANIME") continue
                anime(m, n.jAt("episode").jInt(), n.jAt("airingAt").jLong(), listOf("large", "extraLarge"))?.let { out.add(it) }
            }
            if (pages.any { it.jAt("pageInfo").jAt("hasNextPage").jBool() == false }) break
        }
        return out
    }

    /** The dubbed episodes, from the schedule the Mac reads. */
    private suspend fun dubs(): List<Release> =
        json("https://raw.githubusercontent.com/RockinChaos/AniSchedule/master/raw/v2/dub-schedule.json").jList().flatMap { m ->
            m.jAt("airingSchedule").jAt("nodes").jList().mapNotNull { n -> anime(m, n.jAt("episode").jInt(), n.jAt("airingAt").jLong(), listOf("extraLarge", "medium")) }
        }

    private fun anime(m: JsonElement?, episode: Int?, at: Long?, poster: List<String>): Release? {
        if (episode == null || at == null || m.jAt("isAdult").jBool() == true || m.jAt("format").jText() == "MOVIE") return null
        val id = m.jAt("idMal").jInt()?.let { "mal:$it" } ?: m.jAt("id").jInt()?.let { "anilist:$it" } ?: return null
        val name = m.jAt("title").jAt("english").jFull()?.trim() ?: m.jAt("title").jAt("romaji").jFull()?.trim() ?: "Untitled"
        return Release(
            Meta(
                id = id, type = "series", name = name.replaceFirst(Regex("\\bSeason\\s+(\\d+)", RegexOption.IGNORE_CASE), "S$1"),
                poster = poster.firstNotNullOfOrNull { m.jAt("coverImage").jAt(it).jFull() },
                background = m.jAt("bannerImage").jFull(), description = m.jAt("description").jFull()?.withoutTags,
                imdbRating = m.jAt("averageScore").jDouble()?.let { oneDecimal(it / 10) },
            ),
            episode = SeasonNumber(1, episode), date = clock.wall(at * 1000).date, at = at * 1000, isAnime = true, plainNumber = true,
        )
    }

    companion object {
        private const val KEPT_FOR = 30 * 60_000L
        private const val MOST = 80

        fun animated(meta: JsonObject): Boolean =
            (meta["genres"].jStrings() ?: meta["genre"].jStrings() ?: emptyList()).any { it.lowercase() == "animation" || it.lowercase() == "anime" }

        /** The month's episodes and films, each once. */
        fun releases(shows: List<Pair<Saved, Show?>>, films: List<Release?>, prefix: String): List<Release> {
            // The same anime is often there twice, by its own id and by its IMDb or TMDB one, under
            // other names and dates: its own says it better, where it has any dates at all.
            val covered = shows.mapNotNull { it.second }.filter { it.episodes.isNotEmpty() }.flatMap { it.also }.toSet()
            var out = mutableListOf<Release>()
            for ((s, found) in shows) {
                if (found == null) continue
                val own = if (s.id.startsWith("tt")) s.id.substringBefore(':') else s.id
                if (found.also.isEmpty() && own in covered) continue
                val name = found.name.ifEmpty { s.name }
                for (e in found.episodes) {
                    if (!e.date.startsWith(prefix) || (e.number.season == 0 && e.number.episode == 0)) continue
                    out.add(Release(
                        Meta(id = s.id, type = "series", name = name, poster = found.poster ?: e.still, description = e.overview, imdb_id = if (s.id.startsWith("tt")) own else null),
                        e.number, e.name, e.date, e.at, found.isAnime, vote = e.vote,
                    ))
                }
            }
            out.addAll(films.filterNotNull().filter { it.date.startsWith(prefix) })

            fun plain(s: String) = s.lowercase().filter { it in 'a'..'z' || it in '0'..'9' }
            val once = out.distinctBy { "${it.isMovie}|${plain(it.title.name)}|${it.number.orEmpty()}|${it.date}" }
            // TMDB puts a sequel into the season before it, so one airing can come as S1E14 and as
            // S2E3. Of several seasons of a show on one day, the newest is the real one.
            val newest = HashMap<String, Int>()
            for (r in once) r.episode?.let { val k = plain(r.title.name) + r.date; newest[k] = maxOf(newest[k] ?: 0, it.season) }
            return once.filter { r -> r.episode?.let { it.season == newest[plain(r.title.name) + r.date] } ?: true }.sortedBy { it.date }
        }

        /** Every list's titles, in the lists' order. One that fails leaves the rest; when all do, it is said. */
        suspend fun <T> gathered(asks: List<suspend () -> List<T>>): List<T> {
            val answers = coroutineScope {
                asks.map { ask -> async { try { Result.success(ask()) } catch (e: CancellationException) { throw e } catch (e: Exception) { Result.failure(e) } } }.awaitAll()
            }
            if (answers.isNotEmpty() && answers.all { it.isFailure }) answers.first().getOrThrow()
            return answers.flatMap { it.getOrElse { emptyList() } }
        }
    }
}

/** A card from one of TMDB's answers; `kind` is "movie" or "tv". */
internal fun tmdbCard(e: JsonElement, kind: String): Meta? {
    val number = e.jAt("id").jLong() ?: return null
    val name = e.jAt("title").jFull() ?: e.jAt("name").jFull() ?: return null
    val vote = e.jAt("vote_average").jDouble() ?: 0.0
    return Meta(
        id = "tmdb:$kind:$number", type = if (kind == "movie") "movie" else "series", name = name,
        poster = e.jAt("poster_path").jFull()?.let { imageUrl(it, "w342") },
        background = e.jAt("backdrop_path").jFull()?.let { imageUrl(it, "w780") },
        description = e.jAt("overview").jFull(),
        releaseInfo = (e.jAt("release_date").jFull() ?: e.jAt("first_air_date").jFull())?.take(4),
        imdbRating = if (vote > 0) oneDecimal(vote) else null,
    )
}

/** The words of a text that came as HTML. */
val String.withoutTags: String
    get() = replace(Regex("<br\\s*/?>", RegexOption.IGNORE_CASE), " ").replace(Regex("<[^>]*>"), "").replace(Regex("\\s+"), " ").trim()
