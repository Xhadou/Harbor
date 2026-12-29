package app.harbor.core.titles

import app.harbor.core.base.trKey
import java.text.Normalizer
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject

// What Information says beyond TMDB: the work a film or show is based on (wikidata-graph.ts), what a
// film was shot on (shotonwhat-parser.ts) and the podcasts that talked about it (podcast-criticism).

data class TitleBackground(
    val adaptation: Adaptation? = null,
    val production: ProductionFacts? = null,
    val talks: List<PodcastTalk> = emptyList(),
)

/** The book or play behind it, and what else was made of that. */
@Serializable
data class Adaptation(val title: String, val authors: List<String>, val year: Int? = null, val versions: List<Version> = emptyList()) {
    @Serializable
    data class Version(val tmdb: Int, val name: String, val year: Int? = null, val isMovie: Boolean) {
        val id: String get() = "tmdb:${if (isMovie) "movie" else "tv"}:$tmdb"
    }
}

/** Cameras, lenses and film, as shotonwhat.com lists them. */
data class ProductionFacts(
    val acquisition: String? = null,
    val cameras: List<String> = emptyList(),
    val lenses: List<String> = emptyList(),
    val stock: List<String> = emptyList(),
    val width: String? = null,
    val aperture: String? = null,
    val ratio: String? = null,
    val finish: String? = null,
    val page: String,
) {
    val isEmpty: Boolean
        get() = listOf(acquisition, width, aperture, ratio, finish).all { it == null } && cameras.isEmpty() && lenses.isEmpty() && stock.isEmpty()

    /** Information's lines for it, label to words (production-rows.tsx). */
    val lines: List<Pair<String, List<String>>>
        get() {
            // "Celluloid" and "Digital Cinema" have words of their own.
            val medium = acquisition?.let {
                if (it.contains("celluloid", true)) trKey("Film") else if (it.lowercase() == "digital cinema") trKey("Digital") else it
            }
            return listOf(
                trKey("Shot on") to listOfNotNull(medium, width, aperture),
                (if (cameras.size == 1) trKey("Camera") else trKey("Cameras")) to cameras,
                (if (lenses.size == 1) trKey("Lens") else trKey("Lenses")) to lenses,
                trKey("Film stock") to stock,
                trKey("Finish") to listOfNotNull(finish, ratio),
            ).filter { it.second.isNotEmpty() }
        }
}

data class PodcastTalk(
    val id: String,
    val title: String,
    val show: String,
    /** Its page at Apple Podcasts. */
    val page: String? = null,
    val artwork: String? = null,
    val minutes: Int,
    val year: Int? = null,
)

class TitleBackgrounds(
    private val kept: TitleStore,
    version: String,
    private val send: Send = netSend,
    private val clock: () -> Long = System::currentTimeMillis,
) {
    @Serializable
    private data class Kept(val at: Long, val family: Adaptation? = null)

    @Serializable
    private data class Crew(val at: Long, val films: List<SharedCrewFilm>)

    private class Made(val facts: ProductionFacts?)

    private val agent = "Harbor/$version"
    private val made = java.util.concurrent.ConcurrentHashMap<String, Made>()
    private val heard = java.util.concurrent.ConcurrentHashMap<String, List<PodcastTalk>>()

    suspend fun adaptation(imdb: String): Adaptation? {
        if (!TT.matches(imdb)) return null
        kept.get(imdb)?.let { runCatching { Json.decodeFromString<Kept>(it) }.getOrNull() }
            ?.let { if (clock() - it.at < MONTH) return it.family }
        val (s, v) = coroutineScope {
            val first = async { ask(sources(imdb)) }
            val second = async { ask(versions(imdb)) }
            first.await() to second.await()
        }
        if (s == null) return null
        val family = family(s, v.orEmpty())
        // Without the other versions it is shown but not kept.
        if (v != null) kept.set(imdb, Json.encodeToString(Kept(clock(), family)))
        return family
    }

    /** Films at least three of its crew worked on too, those with most of them first. */
    suspend fun sharedCrew(imdb: String): List<SharedCrewFilm> {
        if (!TT.matches(imdb)) return emptyList()
        val name = "crew:$imdb"
        kept.get(name)?.let { runCatching { Json.decodeFromString<Crew>(it) }.getOrNull() }
            ?.let { if (clock() - it.at < MONTH) return it.films }
        val films = films(ask(crew(imdb)) ?: return emptyList())
        kept.set(name, Json.encodeToString(Crew(clock(), films)))
        return films
    }

    private suspend fun ask(query: String): List<JsonObject>? {
        val r = withTimeoutOrNull(12_000) {
            send(HttpAsk("GET", "https://query.wikidata.org/sparql?format=json&query=${encoded(query)}", mapOf("Accept" to "application/sparql-results+json", "User-Agent" to agent)))
        }
        val bindings = r?.takeIf { it.ok }?.json["results"]["bindings"] as? kotlinx.serialization.json.JsonArray ?: return null
        return bindings.mapNotNull { it.obj }
    }

    suspend fun production(title: String, original: String?, year: Int?, imdb: String?): ProductionFacts? {
        if (year == null) return null
        val key = "${imdb ?: ProductionPage.slug(title)}:$year"
        made[key]?.let { return it.facts }
        val titles = listOfNotNull(title, original).filter { it.isNotBlank() }
        var found: ProductionFacts? = null
        var answered = true
        for (s in ProductionPage.slugs(title, original, year)) {
            val url = "https://shotonwhat.com/$s"
            val r = withTimeoutOrNull(9000) { send(HttpAsk("GET", url, mapOf("Accept" to "text/html", "User-Agent" to agent))) }
            if (r == null) { answered = false; continue }
            val facts = if (r.ok) ProductionPage.of(r.body)?.facts(url, imdb, titles, year) else null
            if (facts != null) {
                found = facts.takeUnless { it.isEmpty }
                break
            }
        }
        if (answered || found != null) made[key] = Made(found)
        return found
    }

    suspend fun talks(title: String, original: String?, year: Int?, directors: List<String>): List<PodcastTalk> {
        val name = title.trim()
        if (name.length < 2) return emptyList()
        val key = listOf(name, original.orEmpty(), "${year ?: 0}", directors.joinToString("/")).joinToString("|").lowercase()
        heard[key]?.let { return it }
        val term = directors.firstOrNull()?.let { "$name $it" } ?: name
        val r = withTimeoutOrNull(9000) { send(HttpAsk("GET", "https://itunes.apple.com/search?media=podcast&entity=podcastEpisode&limit=25&term=${encoded(term)}")) }
        val list = r?.takeIf { it.ok }?.json["results"] as? kotlinx.serialization.json.JsonArray ?: return emptyList()
        val titles = listOf(name) + listOfNotNull(original?.takeIf { it.trim().lowercase() != name.lowercase() })
        return PodcastRank.kept(list.mapNotNull { it.obj }, titles, year, directors).also { heard[key] = it }
    }

    companion object {
        private const val MONTH = 30L * 24 * 3_600_000
        private val TT = Regex("tt\\d+")

        private fun value(r: JsonObject, k: String): String? = r[k]["value"].content?.trim()

        /** Of several works, the one with the most other versions; none where nothing more than a name is known. */
        fun family(sources: List<JsonObject>, others: List<JsonObject>): Adaptation? {
            fun named(n: String?) = n?.takeUnless { it.startsWith("http") }
            val by = mutableMapOf<String, MutableList<Adaptation.Version>>()
            for (r in others) {
                val src = value(r, "src") ?: continue
                val n = value(r, "tmdb")?.toIntOrNull() ?: continue
                val name = named(value(r, "otherLabel")) ?: continue
                val v = Adaptation.Version(n, name, value(r, "year")?.toIntOrNull(), value(r, "kind") != "tv")
                val list = by.getOrPut(src) { mutableListOf() }
                if (list.none { it.id == v.id }) list.add(v)
            }
            var best: Adaptation? = null
            var most = -1
            for (r in sources) {
                val src = value(r, "src") ?: continue
                val title = named(value(r, "srcLabel")) ?: continue
                val authors = value(r, "authors").orEmpty().split(" & ").map { it.trim() }
                    .filter { it.isNotEmpty() && !it.lowercase().startsWith("http") && !Regex("Q\\d+").matches(it) }
                val a = Adaptation(title, authors, value(r, "pub")?.toIntOrNull(), by[src].orEmpty().sortedBy { it.year ?: Int.MAX_VALUE })
                val score = a.versions.size * 100 + (if (value(r, "gutId") == null) 0 else 8) + (if (value(r, "olId") == null) 0 else 4) +
                    (if (authors.isEmpty()) 0 else 2) + (if (a.year == null) 0 else 1)
                if (score > most) {
                    most = score
                    best = a
                }
            }
            return best?.takeUnless { it.versions.isEmpty() && it.authors.isEmpty() }
        }

        fun films(rows: List<JsonObject>): List<SharedCrewFilm> = rows.mapNotNull { r ->
            val n = value(r, "tmdb")?.toIntOrNull() ?: return@mapNotNull null
            val name = value(r, "otherLabel")?.takeUnless { it.startsWith("http") } ?: return@mapNotNull null
            val shared = value(r, "shared")?.toIntOrNull()?.takeIf { it > 0 } ?: return@mapNotNull null
            SharedCrewFilm(n, name, shared, value(r, "who").orEmpty().split(" | ").map { it.trim() }.filter { it.isNotEmpty() && !it.startsWith("http") })
        }

        private fun sources(imdb: String) = """
            SELECT ?src ?srcLabel (MIN(?y) AS ?pub) (SAMPLE(?ol) AS ?olId) (SAMPLE(?gut) AS ?gutId) (GROUP_CONCAT(DISTINCT ?authorLabel; separator=" & ") AS ?authors) WHERE {
              ?f wdt:P345 "$imdb" ; wdt:P144 ?src .
              OPTIONAL { ?src wdt:P50 ?author }
              OPTIONAL { ?src wdt:P648 ?ol }
              OPTIONAL { ?src wdt:P2034 ?gut }
              OPTIONAL { ?src wdt:P577 ?d . BIND(YEAR(?d) AS ?y) }
              SERVICE wikibase:label { bd:serviceParam wikibase:language "en,mul". ?src rdfs:label ?srcLabel . ?author rdfs:label ?authorLabel }
            }
            GROUP BY ?src ?srcLabel
            LIMIT 6
        """.trimIndent()

        private fun versions(imdb: String) = """
            SELECT ?src ?other ?otherLabel ?kind ?tmdb (MIN(?y) AS ?year) WHERE {
              ?f wdt:P345 "$imdb" ; wdt:P144 ?src .
              ?other wdt:P144 ?src .
              VALUES (?prop ?kind) { (wdt:P4947 "movie") (wdt:P4983 "tv") }
              ?other ?prop ?tmdb .
              FILTER(?other != ?f)
              OPTIONAL { ?other wdt:P577 ?d . BIND(YEAR(?d) AS ?y) }
              SERVICE wikibase:label { bd:serviceParam wikibase:language "en,mul". ?other rdfs:label ?otherLabel }
            }
            GROUP BY ?src ?other ?otherLabel ?kind ?tmdb
            ORDER BY ?year
            LIMIT 120
        """.trimIndent()

        private fun crew(imdb: String) = """
            SELECT ?other ?otherLabel ?tmdb (COUNT(DISTINCT ?person) AS ?shared) (GROUP_CONCAT(DISTINCT ?personLabel; separator=" | ") AS ?who) WHERE {
              ?f wdt:P345 "$imdb" .
              VALUES ?role { wdt:P57 wdt:P344 wdt:P86 wdt:P1040 wdt:P2554 wdt:P2515 wdt:P58 }
              ?f ?role ?person .
              ?other ?role ?person .
              ?other wdt:P31 wd:Q11424 ; wdt:P4947 ?tmdb .
              FILTER(?other != ?f)
              SERVICE wikibase:label { bd:serviceParam wikibase:language "en,mul". ?other rdfs:label ?otherLabel . ?person rdfs:label ?personLabel }
            }
            GROUP BY ?other ?otherLabel ?tmdb
            HAVING(COUNT(DISTINCT ?person) >= 3)
            ORDER BY DESC(?shared)
            LIMIT 12
        """.trimIndent()
    }
}

/** ShotOnWhat's page. */
class ProductionPage private constructor(private val html: String) {
    /** Null where the page is another film's. */
    fun facts(url: String, imdb: String?, titles: List<String>, year: Int): ProductionFacts? {
        if (!isAbout(imdb, titles, year)) return null
        return ProductionFacts(
            acquisition = first("Acquisition"),
            cameras = collect("cameras", "Cameras", Regex("\\s+Camera$", RegexOption.IGNORE_CASE)),
            lenses = collect("lenses", "Lenses", Regex("\\s+Lenses$", RegexOption.IGNORE_CASE)),
            stock = distinct(values("Film Negative Stock").map { it.first.replace(Regex("\\s+Neg\\.?\\s+Film$", RegexOption.IGNORE_CASE), "").trim() }, 2),
            width = first("Film Negative Width", Regex("\\s+Film\\s+Negative\\s+Width$", RegexOption.IGNORE_CASE)),
            aperture = first("Camera Aperture", Regex("\\s+Camera\\s+Aperture$", RegexOption.IGNORE_CASE)),
            ratio = first("Distributed Aspect Ratio"),
            finish = finish(),
            page = url,
        )
    }

    /** It pads IMDb's numbers in its own ways, so they are compared as numbers. */
    private fun isAbout(imdb: String?, titles: List<String>, year: Int): Boolean {
        fun number(s: String) = s.drop(2).toIntOrNull()?.takeIf { it > 0 }
        val ids = listOf("data-id=\"(tt\\d+)\"", "imdb\\.com/title/(tt\\d+)")
            .flatMap { Regex(it, RegexOption.IGNORE_CASE).findAll(html).map { m -> m.groupValues[1] }.toList() }
            .mapNotNull(::number).toSet()
        val want = imdb?.let(::number)
        if (want != null && ids.isNotEmpty()) return want in ids
        val head = Regex("<meta property=\"og:title\" content=\"([^\"]*)\"", RegexOption.IGNORE_CASE).find(html) ?: return false
        val m = Regex("(.*)\\((\\d{4})\\)").matchEntire(plain(head.groupValues[1])) ?: return false
        val own = slug(m.groupValues[1])
        return m.groupValues[2].toInt() == year && titles.any { own.isNotEmpty() && slug(it) == own }
    }

    /** Text and note. */
    private fun values(label: String): List<Pair<String, String>> {
        val chunk = Regex("<div class=\"tablediv\">\\s*${Regex.escape(label)}\\s*</div>\\s*<div class=\"tablediv_content\">(.*?)</div>", DOTS)
            .find(html)?.groupValues?.get(1) ?: return emptyList()
        return chunk.split(Regex("<br\\s*/?>", RegexOption.IGNORE_CASE)).mapNotNull { part ->
            if ("addinfonow" in part) return@mapNotNull null
            val note = plain(Regex("<small>(.*?)</small>", DOTS).find(part)?.groupValues?.get(1).orEmpty())
            val text = plain(Regex("<a\\b[^>]*>(.*?)</a>", DOTS).find(part)?.groupValues?.get(1) ?: part)
            if (text.isEmpty()) null else text to (Regex("\\((.*)\\)").matchEntire(note)?.groupValues?.get(1) ?: note)
        }
    }

    private fun first(label: String, tail: Regex? = null): String? =
        values(label).firstOrNull()?.let { v -> (tail?.let { v.first.replace(it, "") } ?: v.first).trim().ifEmpty { null } }

    private fun distinct(all: List<String>, most: Int): List<String> = all.filter { it.isNotEmpty() }.distinctBy { it.lowercase() }.take(most)

    private fun collect(facet: String, label: String, tail: Regex): List<String> {
        val units = mutableListOf<Pair<String, String>>()
        for (g in Regex("<div class=\"single_page_group\"><div class=\"tablediv\">([^<]*)</div>(.*?)</div>", DOTS).findAll(html)) {
            val unit = plain(g.groupValues[1])
            for (a in Regex("<a\\b([^>]*)>(.*?)</a>", DOTS).findAll(g.groupValues[2])) {
                if ("addinfonow" in a.groupValues[1]) continue
                val href = Regex("href=\"([^\"]*)\"", RegexOption.IGNORE_CASE).find(a.groupValues[1])?.groupValues?.get(1).orEmpty()
                val name = plain(a.groupValues[2])
                if (name.isNotEmpty() && "/$facet/" in href) units.add(unit to name)
            }
        }
        val collator = java.text.Collator.getInstance()
        val own = units.sortedWith { a, b -> collator.compare(a.first, b.first) }.map { it.second }
        return distinct((own + values(label).map { it.first }).map { it.replace(tail, "").trim() }, 6)
    }

    private fun finish(): String? {
        val v = values("Finishing Method").firstOrNull() ?: return null
        val name = v.first.replace(Regex("\\s+(?:Finishing\\s+)?Process$", RegexOption.IGNORE_CASE), "").trim().ifEmpty { return null }
        return if (v.second.isEmpty()) name else "$name (${v.second})"
    }

    companion object {
        private val DOTS = setOf(RegexOption.IGNORE_CASE, RegexOption.DOT_MATCHES_ALL)

        /** A page that isn't there is short, whatever it says. */
        fun of(html: String): ProductionPage? = if (html.length >= 2000) ProductionPage(html) else null

        fun slug(title: String): String =
            Normalizer.normalize(title, Normalizer.Form.NFKD).replace(Regex("\\p{Mn}+"), "").lowercase()
                .replace(Regex("['’:]"), "").replace(Regex("[^a-z0-9]+"), "-").trim('-')

        fun slugs(title: String, original: String?, year: Int): List<String> {
            if (year !in 1000..9999) return emptyList()
            val short = Regex(":|\\s+-\\s+").find(title)?.let { title.substring(0, it.range.first) } ?: title
            return listOf(title, original.orEmpty(), short).map(::slug).filter { it.isNotEmpty() }.distinct().take(3).map { "$it-$year" }
        }

        private fun plain(raw: String): String =
            CommentText.unescaped(raw.replace(Regex("<[^>]+>"), " ")).replace(Regex("[\\s\\p{Z}]+"), " ").trim()
    }
}

/** For a list that has only the title's number. */
suspend fun versionPoster(tmdb: TmdbAsk, v: Adaptation.Version): String? =
    tmdb.get("${if (v.isMovie) "movie" else "tv"}/${v.tmdb}")?.get("poster_path").content?.let { tmdbImage(it, "w154") }
