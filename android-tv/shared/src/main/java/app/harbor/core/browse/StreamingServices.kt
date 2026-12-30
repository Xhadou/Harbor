package app.harbor.core.browse

import app.harbor.core.base.trKey
import app.harbor.tv.Meta
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/* The streaming services Home leads to and the page of each (providers/streaming.ts, service-catalog.ts). */

data class StreamingService(
    /** The Mac's name for it in `streaming` ("netflix"). */
    val key: String,
    val name: String,
    /** TMDB's numbers for it. */
    val numbers: List<Int>,
    val tint: String,
    /** Ticked until the profile says otherwise. */
    val usual: Boolean = false,
    /** How tall its mark is drawn beside the others, whose is 1. */
    val logoScale: Double = 1.0,
    /** Its mark among the app's pictures. */
    val logo: String = "$key.svg",
) {
    val id: String get() = key
    val ids: String get() = numbers.joinToString("|")

    fun isOn(stored: JsonObject?): Boolean {
        val v = stored?.get(key) as? JsonPrimitive ?: return usual
        return when (v.content) {
            "true", "1" -> true
            "false", "0" -> false
            else -> usual
        }
    }

    /** `streaming` as it is written with this one turned over: each service is in it. */
    fun turned(stored: JsonObject?): JsonObject {
        val o = LinkedHashMap(stored ?: JsonObject(emptyMap()))
        for (s in all) o[s.key] = JsonPrimitive(s.isOn(stored) != (s == this))
        return JsonObject(o)
    }

    companion object {
        val all: List<StreamingService> = listOf(
            StreamingService("netflix", "Netflix", listOf(8), "#E50914", usual = true),
            StreamingService("disney", "Disney+", listOf(337), "#0E47A1", usual = true, logoScale = 46.0 / 32),
            StreamingService("hulu", "Hulu", listOf(15), "#1CE783", usual = true),
            StreamingService("prime", "Prime Video", listOf(9, 119), "#00A8E1", usual = true),
            StreamingService("apple", "Apple TV+", listOf(350), "#FFFFFF", usual = true),
            StreamingService("max", "Max", listOf(1899, 384), "#9B6CFF", usual = true),
            StreamingService("paramount", "Paramount+", listOf(531, 582, 1715, 1854), "#0064FF", usual = true),
            StreamingService("peacock", "Peacock", listOf(386, 387), "#FF7112", usual = true),
            StreamingService("crunchyroll", "Crunchyroll", listOf(283), "#F47521", usual = true),
            StreamingService("amcplus", "AMC+", listOf(526), "#0A9BD8", usual = true),
            StreamingService("starz", "STARZ", listOf(43), "#FFFFFF", usual = true),
            StreamingService("shudder", "Shudder", listOf(99), "#E4181C", usual = true),
            StreamingService("tubi", "Tubi", listOf(73), "#7C3AED"),
            StreamingService("plutotv", "Pluto TV", listOf(300), "#2B2D7C"),
            StreamingService("roku", "The Roku Channel", listOf(207), "#662D91"),
            StreamingService("fubo", "Fubo", listOf(257), "#FA4616"),
            StreamingService("mgmplus", "MGM+", listOf(34, 583, 636), "#C6A15B"),
            StreamingService("philo", "Philo", listOf(2383), "#E5177E"),
            StreamingService("britbox", "BritBox", listOf(151), "#163BD6"),
            StreamingService("acorntv", "Acorn TV", listOf(87), "#6E9F4B"),
            StreamingService("mubi", "MUBI", listOf(11), "#2563C9"),
            StreamingService("curiositystream", "CuriosityStream", listOf(190), "#0089CF"),
            StreamingService("kanopy", "Kanopy", listOf(191), "#E4552A", logo = "kanopy.png"),
            StreamingService("hoopla", "Hoopla", listOf(212), "#0077C8"),
            StreamingService("pbs", "PBS", listOf(209), "#2638C4"),
            StreamingService("cw", "The CW", listOf(83), "#2BA84A"),
            StreamingService("hidive", "HIDIVE", listOf(430), "#00AEEF", logo = "hidive.png"),
        )

        /** The ones ticked in Settings, in the app's order. */
        fun ticked(settings: JsonObject?): List<StreamingService> = all.filter { it.isOn(settings) }

        /** The service TMDB has under this number. */
        fun numbered(n: Int): StreamingService? = all.firstOrNull { n in it.numbers }

        /** The ticked ones that have a page: they are TMDB's, so none without a key or for a kid. */
        fun shown(tmdb: TmdbBrowse, isKid: Boolean): List<StreamingService> =
            if (tmdb.hasKey && !isKid) all.filter { it.key in tmdb.options.services } else emptyList()
    }
}

/** A kind of title a service's page can be kept to; TMDB's genre, 0 for all, null where not asked for. */
data class ServiceCategory(val id: String, val label: String, val films: Int?, val shows: Int?) {
    companion object {
        val all: List<ServiceCategory> = listOf(
            ServiceCategory("all", trKey("All"), 0, 0), ServiceCategory("movies", trKey("Movies"), 0, null),
            ServiceCategory("tv", trKey("TV Shows"), null, 0), ServiceCategory("docs", trKey("Documentaries"), 99, 99),
            ServiceCategory("anim", trKey("Animation"), 16, 16), ServiceCategory("kids", trKey("Kids & Family"), 10751, 10751),
            ServiceCategory("reality", trKey("Reality"), null, 10764), ServiceCategory("action", trKey("Action"), 28, 10759),
            ServiceCategory("comedy", trKey("Comedy"), 35, 35), ServiceCategory("drama", trKey("Drama"), 18, 18),
            ServiceCategory("horror", trKey("Horror"), 27, 9648), ServiceCategory("scifi", trKey("Sci-Fi & Fantasy"), 878, 10765),
            ServiceCategory("thriller", trKey("Thriller"), 53, null), ServiceCategory("romance", trKey("Romance"), 10749, null),
        )
    }
}

/** What is most watched on a service in the profile's country: films and shows apart, up to 200 of each. */
class ServiceTitles(private val tmdb: TmdbBrowse, private val service: StreamingService, private val category: ServiceCategory) {
    data class Shown(
        val films: List<Meta> = emptyList(),
        val shows: List<Meta> = emptyList(),
        /** Both, in the order they came, so that what is on screen stays where it is. */
        val together: List<Meta> = emptyList(),
        val filmsDone: Boolean = false,
        val showsDone: Boolean = false,
        val failure: BrowseFailure? = null,
    ) {
        val done: Boolean get() = filmsDone && showsDone
    }

    private var shown = Shown(filmsDone = category.films == null, showsDone = category.shows == null)
    private var filmPage = 0
    private var showPage = 0
    private val seen = HashSet<String>()
    private val turn = kotlinx.coroutines.sync.Mutex()

    /** The next page of both, or of the one asked for. A page that fails is asked again the next time. */
    suspend fun more(films: Boolean = true, shows: Boolean = true): Shown {
        turn.lock()
        try {
            val askFilms = films && !shown.filmsDone
            val askShows = shows && !shown.showsDone
            if (!askFilms && !askShows) return shown
            val (f, s) = coroutineScope {
                val f = async { if (askFilms) page("movie", category.films ?: 0, filmPage + 1) else null }
                val s = async { if (askShows) page("tv", category.shows ?: 0, showPage + 1) else null }
                f.await() to s.await()
            }
            shown = shown.copy(failure = null)
            f?.let { r ->
                r.fold({ titles ->
                    filmPage++
                    val new = fresh(titles, shown.films.size)
                    val all = shown.films + new
                    shown = shown.copy(films = all, together = shown.together + new, filmsDone = titles.isEmpty() || all.size >= MOST)
                }, { shown = shown.copy(failure = BrowseFailure.of(it)) })
            }
            s?.let { r ->
                r.fold({ titles ->
                    showPage++
                    val new = fresh(titles, shown.shows.size)
                    val all = shown.shows + new
                    shown = shown.copy(shows = all, together = shown.together + new, showsDone = titles.isEmpty() || all.size >= MOST)
                }, { shown = shown.copy(failure = BrowseFailure.of(it)) })
            }
            return shown
        } finally {
            turn.unlock()
        }
    }

    private fun fresh(titles: List<BrowseTitle>, had: Int): List<Meta> =
        titles.filter { it.meta.poster != null && !it.adult }.map { it.meta }.filter { seen.add(it.id) }.take(MOST - had)

    private suspend fun page(kind: String, genre: Int, n: Int): Result<List<BrowseTitle>> {
        val p = mutableMapOf(
            "with_watch_providers" to service.ids, "watch_region" to tmdb.options.region.ifEmpty { "US" },
            "with_watch_monetization_types" to "flatrate|free|ads", "sort_by" to "popularity.desc", "include_adult" to "false",
        )
        if (genre > 0) p["with_genres"] = genre.toString()
        return try {
            Result.success(tmdb.discover(kind, p, n))
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            Result.failure(e)
        }
    }

    private companion object {
        const val MOST = 200
    }
}
