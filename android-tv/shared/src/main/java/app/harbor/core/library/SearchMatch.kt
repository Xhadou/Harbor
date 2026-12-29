package app.harbor.core.library

import app.harbor.core.base.tr
import app.harbor.tv.Meta
import java.text.Normalizer
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonPrimitive

// What search does with its answers (search.ts, search-top-match.ts, search-query.ts).

data class PersonHit(
    /** TMDB's. */
    val id: Int,
    val name: String,
    val photo: String? = null,
    /** Two titles, or what they do ("Directing"). */
    val knownFor: String = "",
    val popularity: Double = 0.0,
) {
    companion object {
        fun from(j: JsonElement): PersonHit? {
            val id = j.jAt("id").jInt() ?: return null
            val name = j.jAt("name").jFull() ?: return null
            val known = j.jAt("known_for").jList().mapNotNull { it.jAt("title").jFull() ?: it.jAt("name").jFull() }.take(2).joinToString(", ")
            return PersonHit(
                id, name, j.jAt("profile_path").jFull()?.let { imageUrl(it, "w185") },
                known.ifBlank { j.jAt("known_for_department").jFull() ?: "Cast" }, j.jAt("popularity").jDouble() ?: 0.0,
            )
        }
    }
}

/** `format`: "TV", "MOVIE", "MUSIC"; the sources spell them their own way. */
data class AnimeHit(val meta: Meta, val format: String? = null, val mal: Int? = null) {
    val id: String get() = meta.id
}

/** What a title-less search asks for: "1999", "Horror", "comedy shows". `kind` is "movie" or "tv". */
data class SearchIntent(val year: Int? = null, val genre: Int? = null, val kind: String, val label: String) {
    companion object {
        fun of(query: String): SearchIntent? {
            val q = query.trim().lowercase()
            if (q.length == 4 && (q.startsWith("19") || q.startsWith("20")) && q.all { it in '0'..'9' }) {
                return SearchIntent(year = q.toInt(), kind = "movie", label = tr("Movies from {year}", "year" to q))
            }
            for ((kind, list, word) in listOf(Triple("movie", movieGenreNames, "movies"), Triple("tv", showGenreNames, "shows"))) {
                val g = list.firstOrNull { q == it.first.lowercase() || q == "${it.first.lowercase()} $word" }
                if (g != null) return SearchIntent(genre = g.second, kind = kind, label = "${g.first} $word")
            }
            return null
        }
    }
}

private fun folded(s: String) = Normalizer.normalize(s, Normalizer.Form.NFKC).lowercase()

/** search-query.ts: the same search, however it was typed. */
fun searchKey(query: String): String = folded(query).split(Regex("\\s+")).filter { it.isNotEmpty() }.joinToString(" ")

/** Letters and digits alone: "Bleach: Thousand-Year Blood War" is "bleach thousand year blood war". */
fun titleKey(name: String): String = folded(name).replace(Regex("[^\\p{L}\\p{N}]+"), " ").trim()

internal fun asciiKey(s: String) = s.lowercase().replace(Regex("[^a-z0-9]+"), " ").trim()

fun sameSearchTitle(name: String?, query: String): Boolean = name != null && titleKey(name) == titleKey(query)

private fun firstYear(s: String?): Int? = s?.let { Regex("[0-9]{4}").find(it)?.value?.toIntOrNull() }

/** The anime the words name: by its whole title, by how it begins (then the franchise's oldest), or the only one that holds them. */
fun animeTopMatch(anime: List<AnimeHit>, query: String): AnimeHit? {
    val wanted = titleKey(query)
    if (wanted.isEmpty()) return null
    anime.firstOrNull { titleKey(it.meta.name) == wanted }?.let { return it }
    val begins = if (wanted.length >= 4) anime.filter { titleKey(it.meta.name).startsWith(wanted) } else emptyList()
    begins.minByOrNull { firstYear(it.meta.releaseInfo) ?: Int.MAX_VALUE }?.let { return it }
    val holds = if (' ' in wanted) anime.filter { wanted in titleKey(it.meta.name) } else emptyList()
    return holds.singleOrNull()
}

/**
 * Whether a title from the general lists is one of these anime. The name isn't enough: "Dune" (2021)
 * isn't the music video "DUNE". Years one apart agree, and a missing one agrees with any.
 */
fun isAnimeTwin(m: Meta, anime: List<AnimeHit>): Boolean {
    val key = titleKey(m.name)
    if (key.isEmpty()) return false
    val year = firstYear(m.releaseInfo)
    return anime.any { a ->
        if (titleKey(a.meta.name) != key || a.format?.trim()?.lowercase() == "music") return@any false
        val its = firstYear(a.meta.releaseInfo)
        year == null || its == null || Math.abs(year - its) <= 1
    }
}

/** TMDB's or an addon's (`configured`), unless an anime has the very title asked for. A music video or a special gives way. */
fun chooseTopMatch(configured: Meta?, anime: List<AnimeHit>, query: String, movies: List<Meta>, shows: List<Meta>): Meta? {
    val hit = animeTopMatch(anime, query)
    if (hit == null || sameSearchTitle(configured?.name, query)) return configured
    val minor = hit.format?.let { it.trim().lowercase() !in setOf("tv", "movie") } ?: false
    if (minor) (movies + shows).firstOrNull { sameSearchTitle(it.name, query) }?.let { return configured ?: it }
    return hit.meta
}

/** The first addon, in their order, with a title: the one that is what was typed, or begins with it. */
fun addonTopMatch(perAddon: List<List<Meta>>, query: String): Meta? {
    val wanted = searchKey(query)
    fun score(m: Meta): Int = searchKey(m.name).let { if (it == wanted) 2 else if (it.startsWith(wanted)) 1 else 0 }
    for (metas in perAddon) {
        val fit = metas.filter { it.name.isNotEmpty() && it.type in setOf("movie", "series", "anime") }
        fit.maxByOrNull(::score)?.let { return it }
    }
    return null
}

/** The first list, then what the second adds to it. */
fun mergeMetas(first: List<Meta>, more: List<Meta>, most: Int = 20): List<Meta> {
    val seen = first.mapTo(HashSet()) { it.id }
    return (first + more.filter { it.id.isNotEmpty() && seen.add(it.id) }).take(most)
}

/** One title under two ids shows once; two of one name stay when their years say they differ. */
fun dedupeByTitle(list: List<Meta>): List<Meta> {
    val seen = HashMap<String, MutableList<String>>()
    return list.filter { m ->
        val key = asciiKey(m.name)
        if (key.isEmpty()) return@filter true
        val year = m.releaseInfo?.take(4).orEmpty()
        if (seen[key]?.any { year.isEmpty() || it.isEmpty() || year == it } == true) return@filter false
        seen.getOrPut(key) { mutableListOf() }.add(year)
        true
    }
}

/** Close enough to be a slip of the keys: one holds the other, or a fifth of the letters differ. */
fun nameClose(name: String, query: String): Boolean {
    val n = name.lowercase().trim()
    val q = query.lowercase().trim()
    if (n.isEmpty() || q.isEmpty()) return false
    if (q in n || n in q) return true
    val row = IntArray(q.length + 1) { it }
    for (i in 1..n.length) {
        var corner = row[0]
        row[0] = i
        for (j in 1..q.length) {
            val change = corner + if (n[i - 1] == q[j - 1]) 0 else 1
            corner = row[j]
            row[j] = minOf(row[j] + 1, row[j - 1] + 1, change)
        }
    }
    return row[q.length] <= maxOf(1, (q.length * 0.2 + 0.5).toInt())
}

/** A profile's last eight searches, newest first (`harbor.search.recent.<profile>`). */
class RecentSearches(private val store: PeopleStore, profile: String, private val isLink: (String) -> Boolean = { "://" in it || it.startsWith("magnet:") }) {
    private val key = "harbor.search.recent.$profile"

    val list: List<String>
        get() {
            val stored = store.string(key)?.let { runCatching { app.harbor.tv.Parser.parseToJsonElement(it) }.getOrNull() }
            return stored.jList().mapNotNull { (it as? JsonPrimitive)?.takeIf { p -> p.isString }?.content }.filter { !isLink(it) }.take(MOST)
        }

    /** A link pasted into the box is never kept. */
    fun add(query: String) {
        val q = query.trim()
        if (q.isNotEmpty() && !isLink(q)) save(listOf(q) + list.filter { it.lowercase() != q.lowercase() })
    }

    fun remove(query: String) = save(list.filter { it != query })
    fun clear() = save(emptyList())
    private fun save(l: List<String>) = store.set(JsonArray(l.take(MOST).map(::JsonPrimitive)).toString(), key)

    private companion object { const val MOST = 8 }
}
