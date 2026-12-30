package app.harbor.core.browse

import app.harbor.core.base.Words
import app.harbor.core.base.tr
import app.harbor.core.base.trKey
import java.util.Locale

/**
 * The names the browsing rules give rows, in the person's language. They come as English text: some
 * are in the tables as they stand, the others are made of a pattern and a genre, a service or a name.
 */
object RowNames {
    /** A row's heading. A collection's and an addon's keep the name their owner gave them. */
    fun title(r: BrowseRow): String =
        if (r.key.startsWith("collection-") || r.key.startsWith("addon:")) r.title else person(r) ?: shown(r.title)

    /** "Top Series on MAL" with its numbers is "Top 10 Series on MAL". Movies' and Shows' own says so already. */
    fun called(r: FeedModel.Row, name: String): String =
        if (r.isTen && r.key != "top10") tr("Top 10 {name}", "name" to name.replace(Regex("^Top[\\s-]*", RegexOption.IGNORE_CASE), "")) else name

    fun shown(name: String): String {
        val words = Words.current
        val whole = words.text(name)
        if (whole != name || words.language == "en") return whole
        for ((head, tail, key) in patterns) {
            if (!name.startsWith(head) || !name.endsWith(tail) || name.length <= head.length + tail.length) continue
            val word = words.text(name.substring(head.length, name.length - tail.length))
            return words.text(key, mapOf("name" to word, "genre" to word, "decade" to word, "service" to word))
        }
        val two = name.split(" + ")
        if (two.size == 2) return tr("{genreA} + {genreB}", "genreA" to words.text(two[0]), "genreB" to words.text(two[1]))
        if (name.endsWith(FILMS)) {
            val land = Genres.country(name.removeSuffix(FILMS))?.let { Locale("", it).getDisplayCountry(Locale.forLanguageTag(words.language)) }
            if (!land.isNullOrEmpty()) return tr("{country} Films", "country" to land)
        }
        return name
    }

    /** "Clint Eastwood's Westerns", of a genre's page. */
    private fun person(r: BrowseRow): String? {
        if (!r.key.startsWith(GenrePerson.ROW)) return null
        val name = r.key.removePrefix(GenrePerson.ROW)
        return tr("{name}'s {sub}", "name" to name, "sub" to Words.current.text(r.title.drop(name.length + 3)))
    }

    private const val FILMS = " Films"

    /** The longest first: "Top Rated Comedy Series" is not "Top" something. */
    private val patterns = listOf(
        Triple("Top Rated ", " Series", trKey("Top Rated {genre} Series")), Triple("Top Rated ", " Movies", trKey("Top Rated Movies: {name}")),
        Triple("Top Rated ", "", trKey("Top Rated {genre}")), Triple("Popular ", " Movies", trKey("Popular Movies: {name}")),
        Triple("Popular ", " Series", trKey("Popular Series: {name}")), Triple("New in ", "", trKey("New in {genre}")),
        Triple("New ", " Series", trKey("New {genre} Series")), Triple("New ", " Movies", trKey("New Movies: {name}")),
        Triple("Hidden Gems from the ", "", trKey("Hidden Gems from the {decade}")), Triple("Hidden ", " Gems", trKey("Hidden Gems: {name}")),
        Triple("Best of the ", "", trKey("Best of the {decade}")), Triple("More from ", "", trKey("More from {name}")),
        Triple("Starring ", "", trKey("Starring {name}")), Triple("Quietly great, ", "", trKey("Quietly great, {decade}")),
        Triple("A Short Tonight: ", " Under 90", trKey("A Short Tonight: {genre} Under 90")), Triple("On ", ", picked for you", trKey("On {service}, picked for you")),
        Triple("Trending in ", "", trKey("Trending in {name}")), Triple("Top ", "", trKey("Top {name}")),
    )
}
