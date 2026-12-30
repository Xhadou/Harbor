package app.harbor.core.browse

import app.harbor.tv.Meta
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlin.math.exp
import kotlin.math.ln
import kotlin.math.sqrt

/** What a title is made of, as far as taste goes: who made it and is in it by TMDB's numbers, its genres, themes, decade and language. */
data class TitleMakeup(
    val cast: List<Int> = emptyList(),
    val directors: List<Int> = emptyList(),
    val creators: List<Int> = emptyList(),
    val genres: List<String> = emptyList(),
    val keywords: List<Int> = emptyList(),
    val decade: String? = null,
    val language: String? = null,
    /** What its people are called; not part of what is kept of a title. */
    val names: Map<Int, String> = emptyMap(),
) {
    val json: JsonObject
        get() {
            fun ids(l: List<Int>) = JsonArray(l.map { JsonPrimitive(it) })
            val o = mutableMapOf<String, JsonElement>(
                "cast" to ids(cast), "directors" to ids(directors), "creators" to ids(creators),
                "genres" to JsonArray(genres.map { JsonPrimitive(it) }), "keywords" to ids(keywords),
            )
            decade?.let { o["decade"] = JsonPrimitive(it) }
            language?.let { o["language"] = JsonPrimitive(it) }
            return JsonObject(o)
        }

    companion object {
        /** All a card knows of its title. */
        fun ofCard(genres: List<String>, releaseInfo: String?) = TitleMakeup(genres = genres, decade = decade(releaseInfo))

        /** TMDB's page of a title. Its genres go by the names the rows are drawn with, whatever language the page came in. */
        fun ofPage(raw: JsonObject, kind: String, cast: List<Int>): TitleMakeup {
            fun ids(list: JsonArray?) = list.orEmpty().mapNotNull { it.obj()?.int("id") }
            fun list(a: String, b: String) = (raw.obj("credits")?.arr(a) ?: raw.obj("aggregate_credits")?.arr(b))
            val made = list("crew", "crew").orEmpty().mapNotNull { it.obj() }.filter { e ->
                e.str("job") == "Director" || e.arr("jobs")?.any { it.obj()?.str("job") == "Director" } == true
            }
            val players = raw.obj(if (raw["aggregate_credits"] == null) "credits" else "aggregate_credits")?.arr("cast").orEmpty().take(5)
            val names = HashMap<Int, String>()
            for (o in made + raw.arr("created_by").orEmpty().mapNotNull { it.obj() } + players.mapNotNull { it.obj() }) {
                val id = o.int("id")
                val name = o.content("name")
                if (id != null && name != null) names[id] = name
            }
            val words = raw.obj("keywords")
            val language = raw.content("original_language")?.trim()?.lowercase()?.takeIf { it.length >= 2 }?.take(2)
            return TitleMakeup(
                cast.take(5), made.mapNotNull { it.int("id") }.distinct(), ids(raw.arr("created_by")),
                Genres.names(ids(raw.arr("genres")), kind), ids(words?.arr("keywords") ?: words?.arr("results")),
                decade(raw.content(if (kind == "movie") "release_date" else "first_air_date")), language, names,
            )
        }

        fun decade(year: String?): String? = year?.take(4)?.takeWhile { it.isDigit() }?.toIntOrNull()?.let { "${it / 10 * 10}s" }

        fun read(e: JsonElement?): TitleMakeup? {
            val o = e.obj() ?: return null
            fun ids(k: String) = o.arr(k).orEmpty().mapNotNull { it.text()?.toDoubleOrNull()?.toInt() }
            return TitleMakeup(ids("cast"), ids("directors"), ids("creators"), o.strings("genres").orEmpty(), ids("keywords"), o.content("decade"), o.content("language"))
        }
    }
}

/**
 * What a profile did with titles, and what it likes by that: the last five hundred things, each
 * weighing by its kind and half as much every ninety days. Kept under the current app's name and shape.
 */
class TasteBook(text: String?) {
    enum class Kind(val raw: String) {
        OPEN("open"), DWELL("dwell"), PLAY("play"), WATCHLIST("watchlist"), WATCHED("watched"), VOTE_UP("vote_up"), VOTE_DOWN("vote_down")
    }

    data class Event(val id: String, val kind: String, val at: Long, val makeup: TitleMakeup?)

    val events = mutableListOf<Event>()
    /** The people of those titles, for the rows named after them. */
    private val names = HashMap<Int, String>()

    init {
        val o = text?.let { Answer(200, it).json.obj() }
        if (o != null) {
            events += o.arr("events").orEmpty().mapNotNull { el ->
                val e = el.obj() ?: return@mapNotNull null
                val id = e.str("id") ?: return@mapNotNull null
                val kind = e.str("kind") ?: return@mapNotNull null
                val at = e["ts"].text()?.toDoubleOrNull()?.toLong() ?: return@mapNotNull null
                Event(id, kind, at, TitleMakeup.read(e["meta"]))
            }.takeLast(MOST)
            for ((k, v) in o.obj("names").orEmpty()) {
                val id = k.toIntOrNull()
                val name = v.text()
                if (id != null && name != null) names[id] = name
            }
        }
    }

    /** The same thing done to the same title again within a minute and a half is one. */
    fun track(id: String, kind: Kind, makeup: TitleMakeup?, now: Long = System.currentTimeMillis()) {
        if (id.isEmpty()) return
        makeup?.names?.let { names.putAll(it) }
        val last = events.lastOrNull()
        if (last != null && last.id == id && last.kind == kind.raw && now - last.at < SAME_WITHIN) {
            if (makeup != null) events[events.size - 1] = last.copy(makeup = makeup)
        } else {
            events.add(Event(id, kind.raw, now, makeup))
            while (events.size > MOST) events.removeAt(0)
        }
    }

    /** What was last learnt of a title, where its card says nothing. */
    fun makeup(of: String): TitleMakeup? = events.lastOrNull { it.id == of && it.makeup?.genres?.isNotEmpty() == true }?.makeup

    fun taste(now: Long = System.currentTimeMillis()): Taste {
        val genres = LinkedHashMap<String, Double>()
        val decades = LinkedHashMap<String, Double>()
        val languages = LinkedHashMap<String, Double>()
        val cast = LinkedHashMap<Int, Double>()
        val directors = LinkedHashMap<Int, Double>()
        val creators = LinkedHashMap<Int, Double>()
        val keywords = LinkedHashMap<Int, Double>()
        var count = 0
        fun <K> MutableMap<K, Double>.add(k: K, w: Double) = put(k, (get(k) ?: 0.0) + w)
        for (e in events) {
            val m = e.makeup ?: continue
            val w = (weights[e.kind] ?: 1.0) * exp(-ln(2.0) * maxOf(0L, now - e.at) / HALF_LIFE)
            if (w == 0.0) continue
            for (id in m.cast) cast.add(id, w)
            for (id in m.directors) directors.add(id, w * 1.2)
            for (id in m.creators) creators.add(id, w * 1.2)
            for (g in m.genres) if (g.isNotEmpty()) genres.add(g, w)
            for (k in m.keywords) keywords.add(k, w)
            m.decade?.let { decades.add(it, w) }
            m.language?.let { languages.add(it, w) }
            count++
        }
        val t = Taste(
            genres = genres, decades = decades, languages = languages, cast = cast, directors = directors, creators = creators,
            keywords = keywords, events = count,
        )
        val known = (t.makers(2) + t.players(2)).toSet()
        return t.copy(names = names.filterKeys { it in known })
    }

    fun text(now: Long = System.currentTimeMillis()): String {
        val t = taste(now)
        fun map(m: Map<String, Double>) = JsonObject(m.toSortedMap().mapValues { JsonPrimitive(it.value) })
        fun ids(m: Map<Int, Double>) = map(m.mapKeys { it.key.toString() })
        val here = events.flatMap { e -> e.makeup?.let { it.cast + it.directors + it.creators }.orEmpty() }.toSet()
        return JsonObject(
            mapOf(
                "events" to JsonArray(events.map { e ->
                    val o = mutableMapOf<String, JsonElement>("id" to JsonPrimitive(e.id), "kind" to JsonPrimitive(e.kind), "ts" to JsonPrimitive(e.at))
                    e.makeup?.let { o["meta"] = it.json }
                    JsonObject(o)
                }),
                "affinity" to JsonObject(
                    mapOf(
                        "cast" to ids(t.cast), "directors" to ids(t.directors), "creators" to ids(t.creators), "genres" to map(t.genres),
                        "keywords" to ids(t.keywords), "decades" to map(t.decades), "languages" to map(t.languages),
                        "totalEvents" to JsonPrimitive(t.events), "lastUpdated" to JsonPrimitive(now),
                    ),
                ),
                "names" to JsonObject(names.filterKeys { it in here }.toSortedMap().entries.associate { it.key.toString() to JsonPrimitive(it.value) }),
            ),
        ).toString()
    }

    companion object {
        const val MOST = 500
        private const val SAME_WITHIN = 90_000L
        private const val HALF_LIFE = 90.0 * 86_400_000
        private val weights = mapOf("open" to 1.0, "play" to 3.0, "dwell" to 2.5, "watchlist" to 4.0, "watched" to 6.0, "vote_up" to 5.0, "vote_down" to -5.0)

        /** Where every profile's lay together once. */
        const val shared = "harbor.discover.v1"
        fun key(profile: String) = "harbor.discover.v1.$profile"
    }
}

/** The heaviest first, those of one weight by number. */
private fun top(m: Map<Int, Double>, n: Int): List<Int> =
    m.entries.sortedWith(compareByDescending<Map.Entry<Int, Double>> { it.value }.thenBy { it.key }).take(n).filter { it.value > 0 }.map { it.key }

fun Taste.makers(n: Int): List<Int> =
    top((directors.keys + creators.keys).associateWith { (directors[it] ?: 0.0) + (creators[it] ?: 0.0) }, n)
fun Taste.players(n: Int): List<Int> = top(cast, n)
fun Taste.themes(n: Int): List<Int> = top(keywords, n)

/** What a card says: how much its genres and decade are liked. */
fun Taste.score(m: Meta): Double {
    val liked = if (m.genres.isEmpty()) 0.0 else m.genres.sumOf { genres[it] ?: 0.0 } / sqrt(m.genres.size.toDouble())
    return 0.8 * liked + 0.4 * (TitleMakeup.decade(m.releaseInfo)?.let { decades[it] } ?: 0.0)
}
