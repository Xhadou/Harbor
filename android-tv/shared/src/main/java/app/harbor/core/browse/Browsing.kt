package app.harbor.core.browse

import app.harbor.tv.Meta
import kotlinx.serialization.json.JsonObject

/** What a profile has already watched, or waved away, by id and by name. */
data class SeenTitles(
    val ids: Set<String> = emptySet(),
    val names: Set<String> = emptySet(),
    /** Titles marked "not for me": never shown. */
    val refused: Set<String> = emptySet(),
) {
    private val watched: Set<String> by lazy { names.mapTo(HashSet()) { it.watchKey } }

    fun has(m: Meta): Boolean =
        m.id in ids || m.imdb_id?.let { it in ids } == true || m.name.watchKey.let { it.isNotEmpty() && it in watched }
}

/** playback-history.ts `watchTitleKey`: a name without its year, case or punctuation. */
val String.watchKey: String
    get() = lowercase().replace(Regex("\\([0-9]{4}\\)"), "").filter { it in 'a'..'z' || it in '0'..'9' }

/**
 * What a profile likes, as the Mac learns it: a weight per genre, decade ("1990s"), language
 * ("fr"), person and theme. Empty, rows are chosen by the day alone.
 */
data class Taste(
    val genres: Map<String, Double> = emptyMap(),
    val decades: Map<String, Double> = emptyMap(),
    val languages: Map<String, Double> = emptyMap(),
    /** By TMDB's numbers. */
    val cast: Map<Int, Double> = emptyMap(),
    val directors: Map<Int, Double> = emptyMap(),
    val creators: Map<Int, Double> = emptyMap(),
    val keywords: Map<Int, Double> = emptyMap(),
    /** The names of the best liked of them. */
    val names: Map<Int, String> = emptyMap(),
    /** How many things it was learnt from. */
    val events: Int = 0,
) {
    val isEmpty: Boolean get() = events == 0 && genres.isEmpty() && decades.isEmpty() && languages.isEmpty()

    companion object {
        /** daily-rows-select.ts `normalizedAffinity`: 0..1 against the strongest. */
        fun share(map: Map<String, Double>, key: String): Double {
            val most = map.values.maxOfOrNull { kotlin.math.abs(it) } ?: 0.0
            return if (most == 0.0) 0.0 else maxOf(0.0, (map[key] ?: 0.0) / most)
        }
    }
}

/**
 * A profile looking for something to watch: its TMDB key, its settings and who it is. The pages
 * are made from this, so the kids' rules hold on every one of them.
 *
 * `kidAge` is null for a grown-up. `gate` is `KidsGate.allowed`; a child's profile made without
 * one gets none of its own rows.
 */
class Browsing(
    val tmdb: TmdbBrowse,
    val kidAge: Int? = null,
    val cinemeta: CinemetaBrowse = CinemetaBrowse(),
    private val gate: suspend (List<Meta>) -> List<Meta> = { if (kidAge == null) it else emptyList() },
) {
    val options: BrowseOptions get() = tmdb.options
    val clock: BrowseClock get() = tmdb.clock
    val isKid: Boolean get() = kidAge != null

    /** The same profile as if its settings hid anime: a PIN can hold that. */
    val withoutAnime: Browsing
        get() = if (options.hideAnime) this else Browsing(tmdb.withoutAnime, kidAge, cinemeta, gate)

    suspend fun allowed(metas: List<Meta>): List<Meta> = gate(metas)

    /** Titles from outside TMDB's lists that anime is to be kept out of. */
    fun shown(metas: List<Meta>): List<Meta> = if (options.hideAnime) metas.filterNot { it.looksAnime } else metas

    /** The profile's own rows (a pinned catalogue, a collection), held to the same rules. */
    fun held(rows: List<RowSpec>): List<RowSpec> = rows.map { r -> r.copy(own = true, fetch = { gate(shown(r.fetch(it))) }) }

    /** One of TMDB's lists as a row. */
    fun row(key: String, title: String, kicker: String? = null, ask: suspend (Int) -> List<BrowseTitle>): RowSpec =
        RowSpec(key, title, kicker) { ask(it).cards() }

    fun row(key: String, title: String, kind: String, params: Map<String, String>, kicker: String? = null): RowSpec =
        row(key, title, kicker) { tmdb.discover(kind, params, it) }

    fun cinemetaRow(key: String, title: String, type: String, genre: String? = null): RowSpec =
        RowSpec(key, title, pages = false) { shown(cinemeta.top(type, genre)).filter { m -> m.poster != null } }

    companion object {
        fun of(
            settings: JsonObject?, tmdbKey: String?, kidAge: Int? = null, fetch: Fetch = NetFetch, clock: BrowseClock = BrowseClock(),
            gate: (suspend (List<Meta>) -> List<Meta>)? = null,
        ) = Browsing(
            TmdbBrowse(tmdbKey, BrowseOptions.from(settings), clock, fetch), kidAge, CinemetaBrowse(fetch),
            gate ?: { if (kidAge == null) it else emptyList() },
        )
    }
}

/** As cards; a title without a poster has none to show. */
fun List<BrowseTitle>.cards(): List<Meta> = filter { it.meta.poster != null && !it.adult }.map { it.meta }

/** anime-detect.ts `metaLooksAnime`, as far as the title itself says. */
val Meta.looksAnime: Boolean
    get() = listOf("kitsu:", "mal:", "anilist:", "anidb:").any { id.startsWith(it) } || genres.any { it.equals("anime", true) }

/** The year it came out, from "2019", "2019-" or "2019–2023". */
val Meta.year: Int? get() = releaseInfo?.trim()?.take(4)?.toIntOrNull()
