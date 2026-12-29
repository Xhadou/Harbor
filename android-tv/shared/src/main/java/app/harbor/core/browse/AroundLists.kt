package app.harbor.core.browse

import app.harbor.core.data.CuratedList
import app.harbor.tv.Meta
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.json.JsonObject
import kotlin.math.ln
import kotlin.math.roundToInt

/** One of the titles a studio's, a network's or a country's facts are taken from. */
data class AroundTitle(
    val meta: Meta,
    val number: Int,
    val imdb: String? = null,
    val year: Int? = null,
    val rating: Double? = null,
    val votes: Int = 0,
    /** In dollars. */
    val revenue: Long = 0,
    val episodes: Int = 0,
    val seasons: Int = 0,
    val onAir: Boolean = false,
    val saga: Saga? = null,
)

/** Someone who is in several of them. */
data class AroundPerson(
    val id: Int,
    val name: String,
    val photo: String?,
    /** What they do behind the camera: "Director". */
    val job: String?,
    val titles: Int = 1,
    val weight: Int = 0,
)

/** Who a studio or a network is; [parent] is the company it belongs to. */
data class AroundDetails(val country: String?, val headquarters: String?, val homepage: String?, val parent: TitleFilter?)

/** Told from a studio's best known, best earning and first titles, as TMDB has no such facts of its own. */
data class AroundFacts(
    val first: AroundTitle? = null,
    /** The titles looked at. */
    val titles: List<AroundTitle> = emptyList(),
    val grossing: List<AroundTitle> = emptyList(),
    val longest: List<AroundTitle> = emptyList(),
    val acclaimed: AroundTitle? = null,
    val sagas: List<Saga> = emptyList(),
    val faces: List<AroundPerson> = emptyList(),
    val makers: List<AroundPerson> = emptyList(),
    /** The three it makes most, those the app has a page for. */
    val genres: List<String> = emptyList(),
) {
    val gross: Long get() = grossing.sumOf { it.revenue }
    val onAir: Int get() = titles.count { it.onAir }

    /** The decades since the first title, the oldest first; none for less than two. */
    fun decades(now: Int): List<Int> {
        val from = first?.year?.let { it / 10 * 10 } ?: return emptyList()
        val to = now / 10 * 10
        return if (from >= to) emptyList() else (from..to step 10).toList()
    }

    companion object {
        const val SAMPLE = 16

        fun of(titles: List<AroundTitle>, credits: List<JsonObject>, genres: List<List<Int>>, first: Int?, isMovie: Boolean): AroundFacts {
            val found = LinkedHashMap<Int, Saga>()
            for (s in titles.mapNotNull { it.saga }) found[s.id] = found[s.id]?.let { it.copy(count = (it.count ?: 0) + 1) } ?: s.copy(count = 1)
            val often = genres.flatten().groupingBy { it }.eachCount().entries.sortedByDescending { it.value }.take(3).map { it.key }
            val cast = Tally()
            val crew = Tally()
            for (c in credits) {
                for (p in c.arr("cast").orEmpty().take(8).mapNotNull { it.obj() }) cast.add(p, null, maxOf(1, 8 - (p.int("order") ?: 8)))
                for (p in c.arr("crew").orEmpty().mapNotNull { it.obj() }) {
                    val job = p.content("job") ?: p.arr("jobs")?.firstOrNull()?.obj()?.content("job") ?: ""
                    if (job !in listOf("Director", "Creator", "Series Director") && !(!isMovie && job == "Writer")) continue
                    crew.add(p, job, if (job == "Director" || job == "Creator") 3 else 1)
                }
            }
            return AroundFacts(
                first = first?.let { n -> titles.firstOrNull { it.number == n } },
                titles = titles,
                grossing = titles.filter { it.revenue > 0 }.sortedByDescending { it.revenue }.take(SAMPLE),
                longest = if (isMovie) emptyList() else titles.filter { it.episodes > 0 }.sortedByDescending { it.episodes }.take(12),
                acclaimed = titles.filter { it.rating != null && it.votes >= 500 }.sortedByDescending { it.rating ?: 0.0 }.firstOrNull(),
                // How many of these titles are in one orders them, and isn't how many films it has.
                sagas = found.values.sortedByDescending { it.count ?: 0 }.map { it.copy(count = null) },
                faces = cast.ranked,
                makers = crew.ranked,
                genres = Genres.names(often, if (isMovie) "movie" else "tv"),
            )
        }
    }

    private class Tally {
        private val people = LinkedHashMap<Int, AroundPerson>()

        fun add(p: JsonObject, job: String?, weight: Int) {
            val id = p.int("id") ?: return
            val name = p.content("name") ?: return
            val had = people[id]
            people[id] = had?.copy(titles = had.titles + 1, weight = had.weight + weight)
                ?: AroundPerson(id, name, p.content("profile_path")?.let { tmdbImage(it, "w185") }, job, weight = weight)
        }

        /** In two titles at least, unless there are hardly any people at all. */
        val ranked: List<AroundPerson>
            get() = people.values.filter { it.titles >= 2 || people.size < 6 }
                .sortedWith(compareByDescending<AroundPerson> { it.titles }.thenByDescending { it.weight }).take(12)
    }
}


/** Someone a genre is known for, from a line of `GenreBook.people`. */
data class GenrePerson(
    val name: String,
    val what: String,
    val craft: AwardWinner.Role,
    /** Shown as themselves, which else doesn't count. */
    val presents: Boolean,
    val related: List<Int>,
    val query: String,
) {
    /** A title of theirs: what they did in it. */
    data class Credit(val title: BrowseTitle, val job: String?, val character: String?, val episodes: Int?) {
        val isShow: Boolean get() = title.kind == "tv"
    }

    /** What they did in the genre, the best first, each title a little up or down. */
    fun best(cast: List<Credit>, crew: List<Credit>, genre: Int): List<BrowseTitle> {
        val jobs = if (craft == AwardWinner.Role.director) setOf("Director") else setOf("Writer", "Screenplay", "Story", "Teleplay")
        val pool = if (craft == AwardWinner.Role.actor) cast.filter { presents || !passing(it) } else crew.filter { (it.job ?: "") in jobs }
        val counts = (listOf(genre) + related).flatMap { same(it) }.toSet()
        fun weight(t: BrowseTitle) =
            t.score * (ln(2.0 + t.votes) / ln(2.0)) * (0.7 + Chance.hash("$name:${t.number}").toDouble() / 4_294_967_295.0 * 0.6)
        return pool.filter { c -> (presents || !c.isShow || (c.episodes ?: 0) >= 2) && c.title.genreIds.any { it in counts } }
            .map { it.title }.distinctBy { it.number }.sortedByDescending { weight(it) }
    }

    companion object {
        /** How the row's key starts; the name follows. */
        const val ROW = "spotlight-"

        fun parse(line: String): GenrePerson {
            val p = line.split('|')
            fun at(i: Int) = p.getOrElse(i) { "" }
            val craft = when (at(2)) {
                "d" -> AwardWinner.Role.director
                "w" -> AwardWinner.Role.writer
                else -> AwardWinner.Role.actor
            }
            return GenrePerson(at(0), at(1), craft, at(3) == "p", at(4).split(',').mapNotNull { it.toIntOrNull() }, at(5).ifBlank { at(0) })
        }

        /** Whom a row of the genre's page is about. */
        fun inRow(key: String, genre: String): GenrePerson? =
            if (!key.startsWith(ROW)) null else GenreBook.people[genre].orEmpty().map(::parse).firstOrNull { it.name == key.removePrefix(ROW) }

        /** Six of the people the genre is known for, others each day. */
        fun daily(genre: String, clock: BrowseClock): List<GenrePerson> {
            val all = GenreBook.people[genre].orEmpty().map(::parse)
            return if (all.size > 6) Chance.Numbers(clock.dayIndex.toUInt(), genre).shuffled(all).take(6) else all
        }

        private fun same(genre: Int): List<Int> = listOfNotNull(genre, Genres.movieToTv[genre]) + Genres.movieToTv.filterValues { it == genre }.keys

        /** As themselves, unnamed or from old footage. */
        private fun passing(c: Credit): Boolean {
            val part = (c.character ?: "").lowercase().trim()
            return listOf("(uncredited)", "archive footage", "archival footage").any { it in part } ||
                part in listOf("self", "himself", "herself", "themselves") || listOf("self ", "himself ", "herself ").any { part.startsWith(it) }
        }
    }
}

private suspend fun <T> tried(block: suspend () -> T): T? =
    try {
        block()
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        null
    }

/** What stands around a studio's, a network's, a country's or a genre's list. */
class AroundLists(private val tmdb: TmdbBrowse, private val isKid: Boolean = false, private val fetch: Fetch = NetFetch) {
    /** Null for a country, and where TMDB doesn't answer. */
    suspend fun details(f: TitleFilter): AroundDetails? {
        if (isKid) return null
        val path = when (f) {
            is TitleFilter.Studio -> "company/${f.id}"
            is TitleFilter.Network -> "network/${f.id}"
            else -> return null
        }
        val o = tried { tmdb.get(path) } ?: return null
        val parent = o.obj("parent_company")?.let { p -> p.int("id")?.let { id -> p.content("name")?.let { TitleFilter.Studio(id, it) } } }
        return AroundDetails(o.content("origin_country"), o.content("headquarters"), o.content("homepage"), parent)
    }

    /** `kind` is "movie" or "tv". Null where TMDB has none of its titles. */
    suspend fun facts(f: TitleFilter, kind: String): AroundFacts? = coroutineScope {
        if (isKid || !f.hasFacts || !tmdb.hasKey) return@coroutineScope null
        val base = f.params(kind)
        val movie = kind == "movie"
        suspend fun list(sort: String, votes: Int): List<BrowseTitle> =
            tried { tmdb.discover(kind, base + mapOf("sort_by" to sort, "vote_count.gte" to votes.toString())) }.orEmpty()
        val popular = async { list("popularity.desc", 50) }
        val earning = async { if (movie) list("revenue.desc", 100) else emptyList() }
        val oldest = async { list((if (movie) "primary_release_date" else "first_air_date") + ".asc", 20) }
        val o = oldest.await()
        val wanted = (popular.await().take(AroundFacts.SAMPLE) + earning.await().take(AroundFacts.SAMPLE) + o.take(1))
            .filterNot { it.adult }.distinctBy { it.number }
        if (wanted.isEmpty()) return@coroutineScope null
        val more = mapOf("append_to_response" to if (movie) "credits,external_ids" else "aggregate_credits,external_ids")
        val known = wanted.map { t -> async { tried { tmdb.get("$kind/${t.number}", more) }?.let { t to it } } }.awaitAll().filterNotNull()
        if (known.isEmpty()) return@coroutineScope null
        AroundFacts.of(
            known.map { around(it.first, it.second) },
            known.map { it.second.obj(if (movie) "credits" else "aggregate_credits") ?: JsonObject(emptyMap()) },
            known.map { k -> k.second.arr("genres").orEmpty().mapNotNull { it.obj()?.int("id") } },
            o.firstOrNull()?.number, movie,
        )
    }

    private fun around(t: BrowseTitle, d: JsonObject): AroundTitle {
        val score = d.num("vote_average") ?: 0.0
        val saga = d.obj("belongs_to_collection")?.let { c ->
            val id = c.int("id") ?: return@let null
            val name = c.content("name") ?: return@let null
            Saga(id, name, c.content("backdrop_path")?.let { tmdbImage(it, "w780") })
        }
        return AroundTitle(
            meta = t.meta, number = t.number, imdb = d.content("imdb_id") ?: d.obj("external_ids")?.content("imdb_id"),
            year = (d.content("release_date") ?: d.content("first_air_date"))?.take(4)?.toIntOrNull()?.takeIf { it > 1880 },
            rating = if (score > 0) (score * 10).roundToInt() / 10.0 else null,
            votes = d.int("vote_count") ?: 0, revenue = d.num("revenue")?.toLong() ?: 0, episodes = d.int("number_of_episodes") ?: 0,
            seasons = d.int("number_of_seasons") ?: 0, onAir = d.content("status") == "Returning Series", saga = saga,
        )
    }

    /** The country's films or shows with the most articles about them. None for less than eight. */
    suspend fun canon(iso: String, kind: String): List<Meta> {
        val country = GenreBook.countries[iso.uppercase()]
        if (isKid || country == null) return emptyList()
        val query = formEncoded(canonQuery(country, kind)).replace("+", "%20")
        val r = withTimeoutOrNull(20_000) {
            tried { fetch.get("https://query.wikidata.org/sparql?format=json&query=$query", mapOf("Accept" to "application/sparql-results+json")) }
        }
        val j = r?.takeIf { it.ok }?.json?.obj() ?: return emptyList()
        val all = canonRead(j, kind)
        return if (all.size < 8) emptyList() else all
    }

    /** `person` finds TMDB's number of them ([Awards.person]); their titles in the genre. */
    suspend fun titlesOf(p: GenrePerson, genre: Int, person: Int): List<Meta> {
        val raw = tmdb.get("person/$person", mapOf("append_to_response" to "combined_credits,external_ids"))
        fun credits(list: String) = raw.obj("combined_credits")?.arr(list).orEmpty().mapNotNull { e ->
            val o = e.obj() ?: return@mapNotNull null
            val kind = o.str("media_type")?.takeIf { it == "movie" || it == "tv" } ?: return@mapNotNull null
            val title = BrowseTitle.read(o, kind, tmdb.options) ?: return@mapNotNull null
            GenrePerson.Credit(title, o.content("job"), o.content("character"), o.int("episode_count"))
        }
        val cast = if (p.craft == AwardWinner.Role.actor || p.presents) credits("cast") else emptyList()
        val crew = if (p.craft == AwardWinner.Role.actor) emptyList() else credits("crew")
        return p.best(cast, crew, genre).filter { it.meta.poster != null && !it.adult }.map { it.meta }
    }

    /** A page of a subject's titles. */
    suspend fun topic(t: GenreBook.Topic, kind: String, page: Int): List<Meta> {
        val ids = coroutineScope {
            t.keywords.map { n ->
                async {
                    val found = tried { tmdb.get("search/keyword", mapOf("query" to n)) }?.arr("results").orEmpty().mapNotNull { it.obj() }
                    (found.firstOrNull { it.content("name")?.trim()?.lowercase() == n } ?: found.firstOrNull())?.int("id")
                }
            }.awaitAll().filterNotNull()
        }
        if (ids.isEmpty()) return emptyList()
        val p = mutableMapOf("sort_by" to "vote_average.desc", "vote_count.gte" to t.votes.toString(), "with_keywords" to ids.joinToString("|"))
        t.genres?.let { p["with_genres"] = it }
        return tmdb.discover(kind, p, page).filter { it.meta.poster != null && !it.adult }.map { it.meta }
    }

    companion object {
        fun canonQuery(country: String, kind: String): String {
            val tv = kind == "tv"
            return """
                SELECT ?w ?wl (MIN(?y) AS ?year) (SAMPLE(?id) AS ?imdb) (SAMPLE(?s) AS ?reach) WHERE {
                  ?w ${if (tv) "wdt:P31/wdt:P279* wd:Q5398426" else "wdt:P31 wd:Q11424"} ; wdt:P495 wd:$country ; wikibase:sitelinks ?s . FILTER(?s >= 5)
                  ?w wdt:P345 ?id
                  OPTIONAL { ?w ${if (tv) "wdt:P580" else "wdt:P577"} ?d BIND(YEAR(?d) AS ?y) }
                  ?w rdfs:label ?wl FILTER(LANG(?wl)="en")
                } GROUP BY ?w ?wl ORDER BY DESC(?reach) LIMIT 120
            """.trimIndent()
        }

        fun canonRead(j: JsonObject, kind: String): List<Meta> =
            j.obj("results")?.arr("bindings").orEmpty().mapNotNull { e ->
                val r = e.obj() ?: return@mapNotNull null
                val id = r.obj("imdb")?.content("value")?.takeIf { it.startsWith("tt") } ?: return@mapNotNull null
                val name = r.obj("wl")?.content("value") ?: return@mapNotNull null
                val year = r.obj("year")?.content("value")?.toIntOrNull()?.takeIf { it > 1880 }
                Meta(
                    id = id, type = if (kind == "tv") "series" else "movie", name = name, poster = "https://images.metahub.space/poster/small/$id/img",
                    background = CuratedList.backdrop(id), releaseInfo = year?.toString(),
                )
            }.distinctBy { it.id }
    }
}
