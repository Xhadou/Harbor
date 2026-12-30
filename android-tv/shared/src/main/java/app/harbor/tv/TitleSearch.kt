package app.harbor.tv

import androidx.compose.runtime.getValue
import androidx.compose.runtime.setValue
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive

/*
 * What a search asks, as the Mac's does (TitleSearch.swift): Cinemeta, TMDB with a key, every
 * installed addon that can be searched, and Kitsu for anime. Cinemeta alone knows few new or
 * regional titles and none that only an addon lists.
 */

/** One place a search asks. [kind] is where its titles go. */
internal class SearchSource(val kind: Kind, val ask: suspend () -> List<Meta>) {
    /** In the order their titles are listed. */
    enum class Kind { TMDB, ADDON, CINEMETA, ANIME }
    /** The two that know most titles and answer at once; the others may take long. */
    val main get() = kind == Kind.TMDB || kind == Kind.CINEMETA
}

/** A search's titles, or why there are none. More can be added at the ends of the rows, never between. */
class Found(rows: List<Row>, /** Nothing found, and nobody answered: that isn't "no such title". */ val failed: Boolean = false) {
    var rows by androidx.compose.runtime.mutableStateOf(rows)
}

/** An addon's catalogs asked at most, so one with fifty doesn't hold up the rest. */
private const val PER_ADDON = 6
/** How long a search waits for its main places, and after them for the others, before it shows what it has. */
private const val PATIENCE_MS = 2_500L
private const val GRACE_MS = 350L
private const val GIVE_UP_MS = 20_000L
/** With nothing found by then it says so; an answer that comes after all still replaces that. */
private const val SAY_SO_MS = 4_000L

/** Live channels aren't titles, and the TV app has no Live TV. */
private val NOT_TITLES = setOf("tv", "channel", "events", "addon_catalog")

internal fun searchSources(query: String, addons: List<Addon>, tmdbKey: String?, anime: Boolean): List<SearchSource> {
    val term = urlPart(query)
    val cinemeta = listOf("movie", "series").map { type ->
        SearchSource(SearchSource.Kind.CINEMETA) { Stremio.catalog(Stremio.CINEMETA, type, "top/search=$term").map { it.typed(type) } }
    }
    val own = addons.filterNot { "cinemeta" in it.base }.flatMap { a ->
        a.catalogs.filter { it.searchable && it.type.lowercase() !in NOT_TITLES }.take(PER_ADDON).map { c ->
            SearchSource(if (c.type == "anime") SearchSource.Kind.ANIME else SearchSource.Kind.ADDON) { Stremio.catalog(a.base, c.type, "${c.id}/search=$term").map { it.typed(c.type) } }
        }
    }
    return listOfNotNull(
        tmdbKey?.let { key -> SearchSource(SearchSource.Kind.TMDB) { Tmdb.search(key, term) ?: error("TMDB didn't answer") } },
        if (anime && query.trim().length >= 2) SearchSource(SearchSource.Kind.ANIME) { Anime.search(term) } else null,
    ) + own + cinemeta
}

internal fun urlPart(s: String): String = java.net.URLEncoder.encode(s.trim(), "UTF-8").replace("+", "%20")

private fun Meta.typed(type: String) = if (this.type.isEmpty()) copy(type = type) else this

/**
 * Asks them all at once. [show] gets what there is as soon as the main places have answered and
 * the others had a moment too, or once the patience is up and there is something; what comes
 * later is added to it, at the rows' ends, so nothing moves under the focus.
 */
@OptIn(kotlinx.coroutines.ExperimentalCoroutinesApi::class)
internal suspend fun search(scope: CoroutineScope, sources: List<SearchSource>, patienceMs: Long = PATIENCE_MS, sayMs: Long = SAY_SO_MS, giveUpMs: Long = GIVE_UP_MS, tmdbFirst: Boolean = true, show: (Found) -> Unit) {
    // In the caller's scope and only waited for so long: a request under way can't be cut short.
    val start = System.nanoTime()
    val asked = sources.map { s -> scope.async(Dispatchers.Default) { runCatching { s.ask() } } }
    try {
        withTimeoutOrNull(patienceMs) {
            asked.filterIndexed { i, _ -> sources[i].main }.awaitAll()
            withTimeoutOrNull(GRACE_MS) { asked.awaitAll() }
        }
        val answered = { asked.any { it.isCompleted && !it.isCancelled && it.getCompleted().isSuccess } }
        var found: Found? = null
        var said = false
        withTimeoutOrNull(giveUpMs) {
            var heard = -1
            while (true) {
                val waiting = asked.count { it.isActive }
                if (waiting != heard) {
                    heard = waiting
                    val rows = searchRows(sources, asked.answers(), tmdbFirst)
                    val shown = found
                    if (shown != null) shown.rows = extended(shown.rows, rows)
                    else if (rows.isNotEmpty()) Found(rows).let { found = it; show(it) }
                }
                if (waiting == 0) break
                if (found == null && !said && answered() && (System.nanoTime() - start) / 1_000_000 > sayMs) { said = true; show(Found(emptyList())) }
                kotlinx.coroutines.delay(150)
            }
        }
        if (found == null && !said) show(Found(emptyList(), failed = !answered()))
    } finally {
        asked.forEach { it.cancel() }
    }
}

@OptIn(kotlinx.coroutines.ExperimentalCoroutinesApi::class)
private fun List<Deferred<Result<List<Meta>>>>.answers(): List<List<Meta>> =
    map { d -> if (d.isCompleted && !d.isCancelled) d.getCompleted().getOrDefault(emptyList()) else emptyList() }

/** A title's name without its punctuation, to know it again under another id; empty when nothing is left of it. */
private fun nameKey(m: Meta) = m.name.lowercase().replace(Regex("[^\\p{L}\\p{N}]+"), " ").trim()

/** The same title under two ids: the names agree, and the years don't disagree. */
private fun same(a: Meta, b: Meta): Boolean {
    if (a.id == b.id) return true
    val x = a.releaseInfo?.take(4).orEmpty()
    val y = b.releaseInfo?.take(4).orEmpty()
    return nameKey(a).isNotEmpty() && nameKey(a) == nameKey(b) && (x.isEmpty() || y.isEmpty() || x == y)
}

/**
 * The rows of a search: films, series, anime. TMDB's best twelve first, then the addons' in
 * turn, then Cinemeta's; a title shows once, by its IMDb id when any of them gave it, which
 * every addon knows. An anime that is among the films or series already isn't listed again.
 * Series come before films when TMDB's best match is one.
 */
internal fun searchRows(sources: List<SearchSource>, answers: List<List<Meta>>, tmdbFirst: Boolean = true): List<Row> {
    fun of(kind: SearchSource.Kind) = sources.indices.filter { sources[it].kind == kind }.map { answers[it] }
    val addons = of(SearchSource.Kind.ADDON)
    // One of each addon's at a time, so the last addon's aren't pushed out by the first one's.
    val inTurn = (0 until (addons.maxOfOrNull { it.size } ?: 0)).flatMap { i -> addons.mapNotNull { it.getOrNull(i) } }
    val tmdb = of(SearchSource.Kind.TMDB).flatten()
    val all = ((if (tmdbFirst) tmdb + inTurn else inTurn + tmdb) + of(SearchSource.Kind.CINEMETA).flatten()).filter { it.id.isNotEmpty() && it.name.isNotBlank() }
    val films = once(all.filter { it.type == "movie" })
    val series = once(all.filter { it.type == "series" })
    val leading = if (tmdbFirst) tmdb.firstOrNull() else inTurn.firstOrNull() ?: tmdb.firstOrNull()
    val seriesFirst = leading?.type == "series"
    val rest = all.filter { it.type != "movie" && it.type != "series" && it.type.lowercase() !in NOT_TITLES }
    val anime = once((of(SearchSource.Kind.ANIME).flatten() + rest).filter { a -> a.id.isNotEmpty() && a.name.isNotBlank() && (films + series).none { same(it, a) } })
    val both = listOf(Row("Films", films), Row("Series", series))
    return ((if (seriesFirst) both.reversed() else both) + Row("Anime and more", anime)).filter { it.items.isNotEmpty() }
}

private fun once(titles: List<Meta>): List<Meta> {
    val byName = HashMap<String, MutableList<Int>>()
    val out = ArrayList<Meta>()
    val ids = HashSet<String>()
    for (m in titles) {
        if (!ids.add(m.id)) continue
        val key = nameKey(m)
        val twin = if (key.isEmpty()) null else byName[key]?.firstOrNull { same(out[it], m) }
        if (twin == null) { byName.getOrPut(key) { ArrayList() }.add(out.size); out.add(m) }
        else if (m.id.startsWith("tt") && !out[twin].id.startsWith("tt")) out[twin] = m.copy(poster = m.poster ?: out[twin].poster, background = m.background ?: out[twin].background)
    }
    return out
}

/** What [now] has beyond [shown], added at the ends: the cards on screen stay where they are. */
internal fun extended(shown: List<Row>, now: List<Row>): List<Row> {
    val rows = shown.map { r -> now.firstOrNull { it.title == r.title }?.let { n -> Row(r.title, r.items + n.items.filter { m -> r.items.none { same(it, m) } }, r.addon) } ?: r }
    return rows + now.filter { n -> shown.none { it.title == n.title } }
}

/** Kitsu's titles for these words, the best known first (TitleSearch.swift `searchAnime`); adult ones left out. */
internal suspend fun Anime.search(term: String): List<Meta> =
    kitsuTitles(Parser.parseToJsonElement(Net.get("https://kitsu.io/api/edge/anime?filter%5Btext%5D=$term&page%5Blimit%5D=8&sort=-userCount")).jsonObject)

internal fun kitsuTitles(page: JsonObject): List<Meta> = page["data"]?.jsonArray.orEmpty().mapNotNull { e ->
    fun JsonObject.text(k: String) = (this[k] as? kotlinx.serialization.json.JsonPrimitive)?.contentOrNull?.takeIf { it.isNotBlank() }
    val a = (e as? JsonObject)?.get("attributes") as? JsonObject ?: return@mapNotNull null
    if (a.text("ageRating") == "R18") return@mapNotNull null
    val poster = a["posterImage"] as? JsonObject
    Meta(
        id = "kitsu:${e["id"]?.jsonPrimitive?.contentOrNull ?: return@mapNotNull null}",
        type = if (a.text("subtype")?.lowercase() == "movie") "movie" else "series",
        name = (a["titles"] as? JsonObject)?.text("en") ?: a.text("canonicalTitle") ?: return@mapNotNull null,
        poster = poster?.text("medium") ?: poster?.text("large"),
        background = (a["coverImage"] as? JsonObject)?.text("large"),
        description = a.text("synopsis"), releaseInfo = a.text("startDate")?.take(4),
        imdbRating = a.text("averageRating")?.toDoubleOrNull()?.let { "%.1f".format(java.util.Locale.US, it / 10) },
    )
}
