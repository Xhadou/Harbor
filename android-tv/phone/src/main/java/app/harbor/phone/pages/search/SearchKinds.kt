package app.harbor.phone.pages.search

import app.harbor.core.base.Words
import app.harbor.core.base.tr
import app.harbor.core.base.trKey
import app.harbor.phone.base.Feed
import app.harbor.phone.base.KindList
import app.harbor.phone.base.ListPage
import app.harbor.phone.base.Page

/** A tile's two colours: a deep one the shadows run into, and a light one. */
data class Tones(val deep: Int, val light: Int) {
    /** Too much the same to stand side by side. */
    fun isLike(other: Tones): Boolean = listOf(16, 8, 0).sumOf { s -> val d = ((deep shr s) and 0xFF) - ((other.deep shr s) and 0xFF); d * d } <= 70 * 70
}

/** What a tile's picture is of. */
sealed interface KindShows {
    data class Genre(val name: String) : KindShows
    data class Languages(val iso: String) : KindShows
    data class Decade(val from: Int) : KindShows
    data object Anime : KindShows
    data object BlackAndWhite : KindShows
}

/** A kind of title to browse by before anything is typed. */
data class SearchKind(
    val id: String, val name: String, val tones: Tones, val goes: Page,
    /** What its picture is of; null for a shelf of a child's, which has titles there. */
    val shows: KindShows? = null,
    /** Its picture is of a film, or, where films are held, of a show. */
    val of: String = "movie",
)

/** A cinema's list is of films, or of its shows where films are held. */
fun KindList.kinds(held: Set<Held>): List<String> {
    val left = held.leaves(listOf("movie", "tv"))
    return if (this == KindList.Bollywood || this == KindList.RegionalIndian) left.take(1) else left
}

fun decadeShown(first: Int): String = "$first–${first + 9}"

val KindList.title: String get() = when (this) {
    KindList.Bollywood -> tr("Bollywood")
    KindList.RegionalIndian -> tr("Regional Indian")
    KindList.Awards -> tr("Award Winning")
    is KindList.Decade -> when (from) {
        1970 -> tr("From the 70s"); 1980 -> tr("From the 80s"); 1990 -> tr("From the 90s"); 2000 -> tr("From the 2000s"); 2010 -> tr("From the 2010s")
        else -> decadeShown(from)
    }
}

/** Tamil, Telugu, Malayalam, Kannada, Bengali, Marathi, Punjabi, Gujarati. */
const val regionalLanguages = "ta|te|ml|kn|bn|mr|pa|gu"

/** The tiles under the field. Each kind keeps its colours, chosen so that no tile stands beside one like it. */
object SearchKinds {
    /** [shelves]: a child's own (key and title), which are its only kinds. Without a TMDB key what needs none stays. */
    fun offered(movies: Boolean, anime: Boolean, catalogs: Boolean, held: Set<Held>, kid: Boolean, key: Boolean, shelves: List<Pair<String, String>>): List<SearchKind> {
        if (kid) return apart(shelves.map(::shelf))
        val out = all().filter { k -> if (k.id == "Animation") anime else key || !keyed(k) }.mapNotNull { open(it, held) }.toMutableList()
        if (anime) out.add(minOf(12, out.size), SearchKind("anime", tr("Anime"), Tones(0x8A6A12, 0xF3E3B0), Page.OfFeed(Feed.Anime), KindShows.Anime))
        // Its lists don't follow what is held.
        if (!key && catalogs && held.isEmpty()) out.add(SearchKind("catalogs", tr("nav.catalogs"), Tones(0x1268C8, 0xBFE3FF), Page.Catalogues))
        return apart(out)
    }

    /** It without what is held; null where that leaves nothing to see. */
    private fun open(k: SearchKind, held: Set<Held>): SearchKind? {
        val page = k.goes
        val kinds = when {
            page is Page.Grid && page.list is ListPage.Genre -> listOfNotNull("movie", "tv".takeIf { k.id in showGenres })
            page is Page.Grid && page.list is ListPage.Filter -> listOf("movie", "tv")
            page is Page.Kind -> page.list.kinds(held)
            else -> listOf("movie")
        }
        val first = held.leaves(kinds).firstOrNull() ?: return null
        val goes = when {
            first == "movie" || page !is Page.Grid -> page
            page.list is ListPage.Genre -> Page.Grid(ListPage.Genre(showGenres[k.id] ?: page.list.id, page.list.name, first))
            page.list is ListPage.Filter -> Page.Grid(page.list.copy(kind = first))
            else -> page
        }
        return k.copy(goes = goes, of = first)
    }

    /**
     * In their order, but that no tile is like the one beside or above it, three or four in a row: where some are left
     * out, the next that isn't comes first.
     */
    fun apart(kinds: List<SearchKind>): List<SearchKind> {
        var steps = 0
        fun go(out: List<SearchKind>, rest: List<SearchKind>): List<SearchKind>? {
            steps++
            if (rest.isEmpty()) return out
            if (steps >= 2000) return null
            val n = out.size
            val beside = listOf(if (n % 12 == 0) -1 else n - 1, n - 3, n - 4).filter { it >= 0 }.map { out[it].tones }
            for (k in rest) if (beside.none(k.tones::isLike)) go(out + k, rest - k)?.let { return it }
            return null
        }
        return go(emptyList(), kinds) ?: kinds
    }

    /** What only TMDB can list. */
    private fun keyed(k: SearchKind): Boolean = when (val p = k.goes) {
        is Page.Kind -> p.list != KindList.Awards
        is Page.Grid -> when (val l = p.list) { is ListPage.Genre -> l.name == "Music"; is ListPage.Filter -> true; else -> false }
        else -> false
    }

    private val showGenres = mapOf(
        "Action" to 10759, "Adventure" to 10759, "Comedy" to 35, "Drama" to 18, "Family" to 10751, "Sci-Fi" to 10765, "Crime" to 80,
        "Fantasy" to 10765, "Mystery" to 9648, "Documentary" to 99, "Animation" to 16, "War" to 10768, "Western" to 37,
    )

    private fun genre(name: String, id: Int, deep: Int, light: Int) =
        SearchKind(name, Words.current.text(name), Tones(deep, light), Page.Grid(ListPage.Genre(id, name, "movie")), KindShows.Genre(name))

    /** Its page is called by the language, and so is the tile. */
    private fun language(iso: String, key: String, english: String, deep: Int, light: Int) = SearchKind(
        "lang-$iso", Words.current.text(key), Tones(deep, light), Page.Grid(ListPage.Filter(mapOf("with_original_language" to iso), english, "movie")), KindShows.Languages(iso),
    )

    private fun own(id: String, list: KindList, shows: KindShows?, deep: Int, light: Int) = SearchKind(id, list.title, Tones(deep, light), Page.Kind(list), shows)

    private fun all(): List<SearchKind> = listOf(
        own("bollywood", KindList.Bollywood, KindShows.Languages("hi"), 0x5B2BE0, 0xFFC07A), own("regional", KindList.RegionalIndian, KindShows.Languages(regionalLanguages), 0xB8860B, 0xFFF0A8),
        genre("Action", 28, 0xE0430F, 0xF2E2A0), genre("Adventure", 12, 0x7FA80A, 0xF0EE96), genre("Comedy", 35, 0x1FA85C, 0x66EBFA), genre("Drama", 18, 0x1268C8, 0xD8D3CB),
        genre("Horror", 27, 0xA8101F, 0xFFC27A), genre("Romance", 10749, 0xC2456E, 0xF7C3CF), genre("Family", 10751, 0xE08A00, 0xFFF3B0),
        genre("Sci-Fi", 878, 0x4A2FD8, 0x7FE3FF), genre("Thriller", 53, 0xF26B1D, 0xFFE45C), genre("Crime", 80, 0x6B4E9E, 0xEBD9C0),
        language("ko", trKey("Korean"), "Korean", 0x0F7A5A, 0xD9E8B0), genre("Fantasy", 14, 0xA922C9, 0xF5B8FF),
        genre("Mystery", 9648, 0x0B6E80, 0xC7F0DC), genre("Documentary", 99, 0xD0700C, 0xFFD27A), genre("Animation", 16, 0xE0218A, 0xFFD9A0),
        own("awards", KindList.Awards, null, 0x1552E0, 0xFFB3C7), genre("History", 36, 0xB4246E, 0xFFB638), genre("War", 10752, 0x5C7A2E, 0xE3E0B4),
        genre("Music", 10402, 0x8C2BD9, 0xFF8FD0), genre("Western", 37, 0xC4561A, 0xFFD08A), language("fr", trKey("French"), "French", 0x2352C9, 0xFF9E9E),
        own("2010s", KindList.Decade(2010), KindShows.Decade(2010), 0x12A38F, 0xD2FFC9), own("2000s", KindList.Decade(2000), KindShows.Decade(2000), 0xC41E7F, 0xFFC98F),
        own("90s", KindList.Decade(1990), KindShows.Decade(1990), 0x4FAE12, 0xFFF27A), own("80s", KindList.Decade(1980), KindShows.Decade(1980), 0x6A1FE0, 0xFF7AC8),
        own("70s", KindList.Decade(1970), KindShows.Decade(1970), 0xB85C14, 0xFFD98A),
        SearchKind("black-and-white", tr("In Black and White"), Tones(0x5E5E5E, 0xFFFFFF), Page.Grid(ListPage.Row(Feed.Movies, "black-and-white", tr("In Black and White"))), KindShows.BlackAndWhite),
    )

    /** By the shelf's own name in the list, so one that is missing today changes no other's colours. */
    private val kids = mapOf(
        "kids-trending-for-kids" to Tones(0xF2551D, 0xFFE45C), "kids-animated-movies" to Tones(0x0E8FD8, 0xFFF0A0), "kids-family-movies" to Tones(0xD42A7C, 0xFFD27A), "kids-g-and-pg-picks" to Tones(0xD42A7C, 0xFFD27A),
        "kids-kids-tv" to Tones(0x4FAE12, 0xFFF27A), "kids-family-tv-nights" to Tones(0x6A3BE0, 0xFFB3E0), "kids-adventures" to Tones(0xE08A00, 0xFFF3B0), "kids-sing-along-and-musicals" to Tones(0x0FA39A, 0xD8FFB0),
        "cinemeta-animation" to Tones(0x0E8FD8, 0xFFF0A0), "cinemeta-family" to Tones(0xD42A7C, 0xFFD27A),
    )

    private fun shelf(s: Pair<String, String>) =
        SearchKind(s.first, s.second, kids[s.first] ?: Tones(0x1268C8, 0xBFE3FF), Page.Grid(ListPage.Row(Feed.Kids, s.first, s.second)))
}
