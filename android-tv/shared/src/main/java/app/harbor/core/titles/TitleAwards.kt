package app.harbor.core.titles

import app.harbor.tv.Net
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement

/** What a title won and was up for, of one prize (awards-block.tsx). */
data class TitleAward(
    /** "oscar", "emmy" */
    val id: String,
    val entries: List<Entry>,
    /** The prize's short name, from the awards catalogue. */
    val shorthand: String = id,
) {
    data class Entry(val category: String?, val year: Int?, val won: Boolean, val people: List<String>)

    val wins: Int get() = entries.count { it.won }
    val nominations: Int get() = entries.count { !it.won }

    /** Those with a category, newest first. */
    fun listed(won: Boolean): List<Entry> = entries.filter { it.won == won && it.category != null }.sortedByDescending { it.year ?: 0 }

    /** "2020", "2019–2021" */
    val years: String? get() = span(entries.mapNotNull { it.year })

    companion object {
        val order = "oscar emmy bafta bafta_tv golden_globe sag critics_choice cannes venice berlin cesar goya blue_dragon baeksang bifa spirit annie saturn".split(" ")
        private val corner = "oscar emmy bafta bafta_tv golden_globe sag cannes venice berlin critics_choice spirit annie saturn cesar goya blue_dragon baeksang bifa".split(" ")
        private val prestige = "oscar cannes emmy golden_globe bafta venice berlin sag critics_choice bafta_tv".split(" ")

        fun span(all: List<Int>): String? = if (all.isEmpty()) null else if (all.min() == all.max()) "${all.min()}" else "${all.min()}–${all.max()}"

        /**
         * The two prizes named beside the title's facts, those it won first, and the most renowned of
         * all if it isn't one of them (wikidata.ts `awardSummary`, `pickHeroAwards`).
         */
        fun forCorner(all: List<TitleAward>): List<TitleAward> {
            val ranked = corner.mapNotNull { t -> all.firstOrNull { it.id == t } }.sortedBy { if (it.wins > 0) 0 else 1 }
            val top = ranked.take(2)
            val best = prestige.firstNotNullOfOrNull { t -> ranked.firstOrNull { it.id == t } }
            return if (best == null || top.any { it.id == best.id }) top else top + best
        }
    }
}

/** Wikidata's prizes and nominations of a title (wikidata.ts), kept for a month. */
class WikidataAwards(
    private val kept: TitleStore,
    private val send: Send = netSend,
    private val clock: () -> Long = System::currentTimeMillis,
) {
    @Serializable
    data class Entry(
        val type: String, val name: String, val category: String? = null, val year: Int? = null, val won: Boolean,
        val people: List<String> = emptyList(), val work: String? = null, val imdb: String? = null,
    )

    @Serializable
    private data class Kept(val at: Long, val entries: List<Entry>)

    suspend fun of(imdb: String, series: Boolean): List<Entry> {
        if (!Regex("tt\\d+").matches(imdb)) return emptyList()
        kept.get(imdb)?.let { runCatching { Json.decodeFromString<Kept>(it) }.getOrNull() }
            ?.let { if (clock() - it.at < MONTH) return it.entries }
        val (w, n) = coroutineScope {
            val wins = async { ask("P166", imdb) }
            val noms = async { ask("P1411", imdb) }
            wins.await() to noms.await()
        }
        val all = collapsed(named(rows(w, true) + rows(n, false)), series)
        // Half an answer is shown but not kept.
        if (w != null && n != null) kept.set(imdb, Json.encodeToString(Kept(clock(), all)))
        return all
    }

    /** By prize, as a title's page lists them; `own` is the app's file, for the prizes Wikidata knows nothing of. */
    suspend fun titleAwards(imdb: String?, series: Boolean, own: Map<String, List<TitleAward.Entry>> = emptyMap(), shorthands: Map<String, String> = emptyMap()): List<TitleAward> {
        val asked = imdb?.let { of(it, series) }.orEmpty()
        val by = asked.groupBy { it.type }.mapValues { g -> g.value.map { TitleAward.Entry(it.category, it.year, it.won, it.people) } }.toMutableMap()
        for ((type, entries) in own) by.putIfAbsent(type, entries)
        return TitleAward.order.mapNotNull { t -> by[t]?.let { TitleAward(t, it, shorthands[t] ?: t) } }
    }

    private suspend fun ask(property: String, imdb: String): JsonElement? {
        val r = withTimeoutOrNull(15_000) {
            send(HttpAsk("GET", "https://query.wikidata.org/sparql?format=json&query=${encoded(query(property, imdb))}", mapOf("Accept" to "application/sparql-results+json", "User-Agent" to "Harbor")))
        }
        return r?.takeIf { it.ok }?.json
    }

    companion object {
        private const val MONTH = 30L * 24 * 3_600_000

        fun query(p: String, imdb: String): String = """
            SELECT DISTINCT ?awardLabel ?categoryLabel ?recipientLabel ?date ?workLabel ?workImdb WHERE {
              ?film wdt:P345 "$imdb".
              {
                ?film p:$p ?statement. ?statement ps:$p ?award.
                OPTIONAL { ?statement pq:P585 ?date. }
                OPTIONAL { ?statement pq:P642 ?category. }
                OPTIONAL { ?statement pq:P1686 ?work. OPTIONAL { ?work wdt:P345 ?workImdb. } }
              } UNION {
                ?recipient p:$p ?statement. ?statement pq:P1686 ?film. ?statement ps:$p ?award.
                OPTIONAL { ?statement pq:P585 ?date. }
                OPTIONAL { ?statement pq:P642 ?category. }
                BIND(?film AS ?work)
                OPTIONAL { ?film wdt:P345 ?workImdb. }
              }
              SERVICE wikibase:label { bd:serviceParam wikibase:language "en,mul". }
            }
            LIMIT 400
        """.trimIndent()

        fun rows(answer: JsonElement?, won: Boolean): List<Entry> {
            val by = LinkedHashMap<String, Entry>()
            for (r in answer["results"].objects("bindings")) {
                fun s(k: String) = r[k]["value"].content
                val name = s("awardLabel") ?: continue
                val category = s("categoryLabel") ?: shortened(name)
                val year = s("date")?.take(4)?.toIntOrNull()
                val work = s("workLabel")?.takeUnless { it.startsWith("http") }
                val imdb = s("workImdb")
                val key = "$name|$category|${year ?: 0}|${imdb ?: work.orEmpty()}"
                var e = by[key] ?: Entry(kind(name), name, category, year, won, emptyList(), work, imdb)
                s("recipientLabel")?.let { if (it !in e.people) e = e.copy(people = e.people + it) }
                if (e.work == null) e = e.copy(work = work)
                by[key] = e
            }
            return by.values.filterNot(::wholeBody)
        }

        private val prefixes = listOf(
            "Academy Award for ", "Primetime Creative Arts Emmy Award for ", "Primetime Emmy Award for ", "Creative Arts Emmy Award for ", "Daytime Emmy Award for ", "International Emmy Award for ",
            "Golden Globe Award for ", "British Academy Film Award for ", "BAFTA TV Award for ", "BAFTA Television Award for ", "BAFTA Award for ", "Screen Actors Guild Award for ",
            "Critics' Choice Movie Award for ", "Critics' Choice Television Award for ", "Critics' Choice Documentary Award for ", "Critics' Choice Real TV Award for ", "Critics' Choice Super Award for ",
            "Critics' Choice Award for ", "Annie Award for ", "Independent Spirit Award for ", "Saturn Award for ",
        )

        fun shortened(name: String): String =
            prefixes.firstOrNull { name.startsWith(it) }?.let { name.removePrefix(it).trim().ifEmpty { null } } ?: name

        private val kinds = listOf(
            "oscar" to listOf("academy award", "oscar"), "emmy" to listOf("emmy"), "golden_globe" to listOf("golden globe"), "bafta_tv" to listOf("bafta tv", "bafta television", "british academy television"),
            "bafta" to listOf("bafta", "british academy"), "annie" to listOf("annie award"), "bifa" to listOf("british independent film"), "spirit" to listOf("independent spirit"), "saturn" to listOf("saturn award"),
            "cesar" to listOf("césar award", "cesar award"), "goya" to listOf("goya award"), "blue_dragon" to listOf("blue dragon"), "baeksang" to listOf("baeksang"), "sag" to listOf("screen actors guild", "sag award"),
            "critics_choice" to listOf("critics' choice", "critics choice"), "cannes" to listOf("palme", "cannes"), "venice" to listOf("golden lion", "venice"), "berlin" to listOf("golden bear", "berlin"),
        )

        fun kind(name: String): String {
            val n = name.lowercase()
            return kinds.firstOrNull { k -> k.second.any { it in n } }?.first ?: "other"
        }

        /** "Academy Awards" alone says nothing of what for. */
        private fun wholeBody(e: Entry): Boolean {
            val n = e.name.trim().lowercase()
            val body = n.endsWith(" awards") || n in setOf("cannes film festival", "venice film festival", "berlin international film festival")
            return body && (e.category == null || e.category.trim().lowercase() == n)
        }

        /** The same prize twice, with and without what it was for: the one that says it. */
        private fun named(all: List<Entry>): List<Entry> {
            fun key(e: Entry) = "${e.name}|${e.category.orEmpty()}|${e.year ?: 0}|${e.won}"
            val known = all.filter { it.imdb != null || it.work != null }.map(::key).toSet()
            return all.filter { it.imdb != null || it.work != null || key(it) !in known }
        }

        /**
         * A category once, won rather than nominated; a show's once a year. A film's prizes of one
         * kind were all given in one night, whatever year each was filed under.
         */
        fun collapsed(all: List<Entry>, series: Boolean): List<Entry> {
            val best = LinkedHashMap<String, Entry>()
            fun score(e: Entry) = (if (e.won) 1000 else 0) + e.people.size
            for (e in all) {
                val k = "${e.name.lowercase()}|${e.category.orEmpty().lowercase()}" + if (series) "|${e.year ?: 0}" else ""
                val had = best[k]
                if (had == null) { best[k] = e; continue }
                val (w, l) = if (score(e) > score(had)) e to had else had to e
                best[k] = w.copy(year = listOfNotNull(w.year, l.year).maxOrNull(), people = w.people.ifEmpty { l.people })
            }
            val out = best.values.toList()
            if (series) return out
            val night = out.filter { it.year != null }.groupBy { it.type }.mapValues { g -> g.value.maxOf { it.year!! } }
            return out.map { e -> night[e.type]?.let { e.copy(year = it) } ?: e }
        }
    }
}
