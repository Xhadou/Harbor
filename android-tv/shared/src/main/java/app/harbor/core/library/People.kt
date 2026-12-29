package app.harbor.core.library

import app.harbor.tv.HttpError
import app.harbor.tv.Meta
import app.harbor.tv.Net
import app.harbor.tv.Parser
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withPermit
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/** A person's page (person.tsx). */
data class PersonPage(
    val id: Int,
    val name: String,
    val photo: String? = null,
    /** "Acting", "Directing": what TMDB knows them for. */
    val department: String? = null,
    val born: String? = null,
    val died: String? = null,
    val place: String? = null,
    /** Without the asterisks TMDB's texts put around titles. */
    val bio: String? = null,
    val imdbId: String? = null,
    /** The most popular first. */
    val cast: List<PersonCredit> = emptyList(),
    val crew: List<PersonCredit> = emptyList(),
) {
    private val acts: Boolean get() = department.orEmpty() in setOf("", "Acting", "Actors")

    /** The dozen titles they are known for, by their own craft. */
    val knownFor: List<PersonCredit>
        get() {
            val pool = if ((department ?: "Acting") == "Acting") cast.filter { !it.isCameo } else crew.filter { it.department == department }.distinct { it.media }
            return pool.sortedByDescending { it.notable }.take(12)
        }

    /** Their best rated parts; none at all when there are fewer than three. */
    val topPerformances: List<PersonCredit>
        get() = cast.filter { !it.isCameo }.best(12).let { if (it.size < 3) emptyList() else it }

    /** The picture behind the page's top. */
    val backdrop: String? get() = knownFor.firstNotNullOfOrNull { it.meta.background }

    fun filmography(sort: FilmographySort = FilmographySort.popularity, minRating: Double = 0.0) = Filmography(cast, crew, sort, minRating)

    /** How many of their films were watched, of how many; null for fewer than five films, or none watched. */
    fun completion(watched: (Meta) -> Boolean): Pair<Int, Int>? {
        val films = if (acts) cast.filter { !it.isShow && !it.isCameo } else {
            val jobs = FilmographyGroup.craft(department.orEmpty())?.jobs.orEmpty()
            crew.filter { !it.isShow && it.job.orEmpty() in jobs }.distinct { it.id }
        }
        val seen = films.count { watched(it.meta) }
        return if (films.size < 5 || seen == 0) null else seen to films.size
    }

    /** How old they are, or were. */
    fun age(clock: BrowseClock = BrowseClock()): Int? {
        fun parts(s: String?) = s.orEmpty().split('-').mapNotNull { it.toIntOrNull() }.takeIf { it.size == 3 }
        val b = parts(born) ?: return null
        val end = parts(died) ?: clock.wall().let { listOf(it.year, it.month, it.day) }
        val before = end[1] < b[1] || (end[1] == b[1] && end[2] < b[2])
        return end[0] - b[0] - if (before) 1 else 0
    }

    /** The text about them, cut at the titles in it that are theirs, so those can be opened (bio.tsx). */
    data class BioPart(val text: String, val credit: PersonCredit? = null)

    val bioParts: List<BioPart>
        get() {
            val bio = bio ?: return emptyList()
            val named = HashMap<String, PersonCredit>()
            for (c in cast + crew) {
                val n = c.meta.name.trim()
                if (n.length < 4) continue
                val had = named[n]
                if (had == null || had.title.popularity < c.title.popularity) named[n] = c
            }
            if (named.isEmpty()) return listOf(BioPart(bio))
            val names = named.keys.sortedWith(compareByDescending<String> { it.length }.thenByDescending { it }).joinToString("|") { Regex.escape(it) }
            val rx = Regex("(?<![\\p{L}\\p{N}])(?:$names)(?![\\p{L}\\p{N}])")
            val out = mutableListOf<BioPart>()
            var at = 0
            for (hit in rx.findAll(bio)) {
                if (hit.range.first > at) out.add(BioPart(bio.substring(at, hit.range.first)))
                out.add(BioPart(hit.value, named[hit.value]))
                at = hit.range.last + 1
            }
            if (at < bio.length) out.add(BioPart(bio.substring(at)))
            return out
        }

    companion object {
        fun plain(bio: String): String = bio.replace(Regex("\\*{1,2}[ \\t]*([^*\\n]{1,160}?)[ \\t]*\\*{1,2}"), "$1")
    }
}

/** What TMDB and the lists are asked with. */
data class PeopleOptions(val tmdbKey: String? = null, val language: String = "en", val hideAdult: Boolean = true, val isKid: Boolean = false) {
    /** Titles and names are asked for in another language than English. */
    val speaksOther: Boolean get() = language.lowercase().substringBefore('-') !in setOf("", "en")
}

/** Where the last lists are kept, for when the service can't be reached. */
interface PeopleStore {
    fun string(key: String): String?
    fun set(value: String, key: String)
}

/**
 * People: the weekly lists, and each one's page. A kid profile has neither, so it is given
 * nothing here. One is made for a profile and kept while it is in use.
 */
class People(
    private val options: PeopleOptions,
    private val service: String,
    private val saved: PeopleStore? = null,
    private val clock: BrowseClock = BrowseClock(),
    private val fetch: suspend (String) -> String = Net::get,
) {
    private val pages = mutableListOf<PersonPage>()
    private val worked = java.util.concurrent.ConcurrentHashMap<Int, List<Collaborator>>()
    private var manifestKept: Pair<Long, PeopleManifest>? = null
    private val lists = java.util.concurrent.ConcurrentHashMap<String, Pair<Long, List<RankedPerson>>>()
    private var popularKept: Pair<Long, List<RankedPerson>>? = null

    private suspend fun tmdb(path: String, params: Map<String, String> = emptyMap()): JsonElement {
        val key = checkNotNull(options.tmdbKey) { "no TMDB key" }
        val query = params.entries.joinToString("") { "&${it.key}=${queryPart(it.value)}" }
        val language = if ("language" in params) "" else "&language=${options.language.ifBlank { "en" }}"
        return Parser.parseToJsonElement(fetch("https://api.themoviedb.org/3/$path?api_key=$key$language$query"))
    }

    private suspend fun <T> quietly(ask: suspend () -> T): T? =
        try { ask() } catch (e: CancellationException) { throw e } catch (_: Exception) { null }

    /** Null when TMDB has no such person. */
    suspend fun person(id: Int): PersonPage? {
        if (options.isKid) return null
        synchronized(pages) { pages.firstOrNull { it.id == id }?.let { pages.remove(it); pages.add(it); return it } }
        val path = "person/$id"
        val raw = try { tmdb(path, mapOf("append_to_response" to "combined_credits,external_ids")) } catch (e: HttpError) { if (e.code == 404) return null else throw e }
        var name = raw.jAt("name").jFull() ?: return null
        fun credits(o: JsonElement, list: String) = o.jAt("combined_credits").jAt(list).jList()
        fun key(e: JsonElement) = "${e.jAt("media_type").jText().orEmpty()}:${e.jAt("id").jText().orEmpty()}"
        val english = HashMap<String, String>()
        if (options.speaksOther) quietly { tmdb(path, mapOf("append_to_response" to "combined_credits", "language" to "en-US")) }?.let { en ->
            if (TitlePeople.isForeign(raw)) name = en.jAt("name").jFull() ?: name
            for (e in credits(en, "cast") + credits(en, "crew")) (e.jAt("title").jFull() ?: e.jAt("name").jFull())?.let { english[key(e)] = it.trim() }
        }
        fun read(list: String) = credits(raw, list).mapNotNull { PersonCredit.from(it, english[key(it)]) }.filter { !(it.title.adult && options.hideAdult) }
        val page = PersonPage(
            id = id, name = name, photo = raw.jAt("profile_path").jFull()?.let { imageUrl(it, "h632") }, department = raw.jAt("known_for_department").jFull(),
            born = raw.jAt("birthday").jFull(), died = raw.jAt("deathday").jFull(), place = raw.jAt("place_of_birth").jFull(),
            bio = raw.jAt("biography").jFull()?.let { PersonPage.plain(it) }, imdbId = raw.jAt("external_ids").jAt("imdb_id").jFull(),
            cast = read("cast").distinct { it.id }.sorted(FilmographySort.popularity), crew = read("crew").sorted(FilmographySort.popularity),
        )
        synchronized(pages) {
            pages.removeAll { it.id == id }
            pages.add(page)
            if (pages.size > MOST_PAGES) pages.removeAt(0)
        }
        return page
    }

    /**
     * Who they often work with (use-collaborators.ts), from the casts of their twenty best known
     * titles; fewer than three are no row. Ask after the page is drawn: it takes twenty requests.
     */
    suspend fun collaborators(page: PersonPage): List<Collaborator> {
        if (options.isKid) return emptyList()
        worked[page.id]?.let { return it }
        val titles = (page.cast + page.crew).filter { !it.isCameo }.distinct { it.media }.sortedByDescending { it.notable }.take(SAMPLE)
        if (titles.isEmpty()) return emptyList()
        val gate = Semaphore(3)
        val found = coroutineScope {
            titles.map { t -> async { gate.withPermit { quietly { peopleIn(t.title) } } } }.awaitAll().filterNotNull()
        }
        check(found.isNotEmpty()) { if (options.tmdbKey == null) "no TMDB key" else "unreachable" }
        val ranked = Collaborator.ranked(found, page.id)
        val row = if (ranked.size < Collaborator.fewest) emptyList() else ranked
        if (found.size * 2 >= titles.size) worked[page.id] = row
        return row
    }

    private suspend fun peopleIn(title: BrowseTitle): TitlePeople {
        val path = "${title.kind}/${title.number}/credits"
        val o = tmdb(path)
        val english = HashMap<Int, String>()
        if (options.speaksOther && (o.jAt("cast").jList() + o.jAt("crew").jList()).any { TitlePeople.isForeign(it) }) {
            quietly { tmdb(path, mapOf("language" to "en-US")) }?.let { en ->
                for (e in en.jAt("cast").jList() + en.jAt("crew").jList()) {
                    val id = e.jAt("id").jInt()
                    val name = e.jAt("name").jFull()
                    if (id != null && name != null) english[id] = name
                }
            }
        }
        return TitlePeople.from("${title.kind}:${title.number}", o, english)
    }

    /** Their place among TMDB's hundred most popular of their department: "Top 12" on their page. */
    suspend fun place(id: Int, department: String?): Int? {
        if (options.isKid) return null
        return quietly { popular() }?.firstOrNull { it.id == id && it.department.raw == (department ?: "Acting") }?.rank
    }

    /** The lists there are; all three when the service can't say. */
    suspend fun sources(): List<PeopleSource> {
        if (options.isKid) return emptyList()
        val found = manifest()?.sources.orEmpty()
        return if (found.isEmpty()) PeopleSource.entries.toList() else PeopleSource.entries.filter { it in found }
    }

    suspend fun countries(): List<PeopleManifest.Country> = if (options.isKid) emptyList() else manifest()?.countries.orEmpty()

    /** One list, the first a hundred of them. Trending and TMDB's own fall back to TMDB when the service has none. */
    suspend fun list(source: PeopleSource, department: PeopleDepartment = PeopleDepartment.acting): PeopleList {
        if (options.isKid) return PeopleList(emptyList(), PeopleList.Origin.service)
        feed(source, department)?.let { return it }
        check(source != PeopleSource.consensus) { "unreachable" }
        val people = popular().filter { it.department == department }
        check(people.isNotEmpty()) { "unreachable" }
        return PeopleList(people, PeopleList.Origin.tmdb)
    }

    private suspend fun feed(source: PeopleSource, department: PeopleDepartment): PeopleList? {
        val key = "harbor.rank.${source.name}:${department.raw}:all.v2"
        val now = clock.now()
        lists[key]?.let { if (now - it.first < FRESH) return PeopleList(it.second, PeopleList.Origin.service) }
        fun read(e: JsonElement?): List<RankedPerson>? {
            val list = e as? kotlinx.serialization.json.JsonArray ?: e.jAt("list") as? kotlinx.serialization.json.JsonArray ?: return null
            return list.mapIndexedNotNull { i, p -> RankedPerson.from(p, i + 1, department) }
        }
        manifest()?.let { manifest ->
            // Only the lists the service says it has are asked for.
            if (source !in manifest.sources) return null
            val json = ask("${source.name}-${department.raw.lowercase()}-all.json")
            val people = read(json)
            if (json != null && people != null) {
                lists[key] = now to people
                saved?.set(JsonObject(mapOf("at" to JsonPrimitive(now), "data" to json)).toString(), key)
                return PeopleList(people, PeopleList.Origin.service)
            }
        }
        lists[key]?.let { return PeopleList(it.second, PeopleList.Origin.kept) }
        val o = saved?.string(key)?.let { runCatching { Parser.parseToJsonElement(it) }.getOrNull() } ?: return null
        val at = o.jAt("at").jLong() ?: return null
        if (now - at >= KEEP) return null
        return read(o.jAt("data"))?.let { PeopleList(it, PeopleList.Origin.kept) }
    }

    private suspend fun manifest(): PeopleManifest? {
        val now = clock.now()
        manifestKept?.let { if (now - it.first < FRESH) return it.second }
        val found = PeopleManifest.from(ask("manifest.json")) ?: return manifestKept?.second
        manifestKept = now to found
        return found
    }

    private suspend fun ask(file: String): JsonElement? = quietly { Parser.parseToJsonElement(fetch("$service/rank/$file")) }

    /** TMDB's popular people (rankings.tsx), five pages of them, in the hundred first of each department. */
    private suspend fun popular(): List<RankedPerson> {
        val now = clock.now()
        popularKept?.let { if (now - it.first < FRESH) return it.second }
        val all = coroutineScope {
            (1..5).map { page -> async { tmdb("person/popular", mapOf("page" to "$page")).jAt("results").jList() } }.awaitAll().flatten()
        }
        val seen = HashSet<Int>()
        val count = HashMap<PeopleDepartment, Int>()
        val people = all.mapNotNull { e ->
            val p = RankedPerson.fromTmdb(e) ?: return@mapNotNull null
            val n = count[p.department] ?: 0
            if (n >= 100 || !seen.add(p.id)) return@mapNotNull null
            count[p.department] = n + 1
            p.copy(rank = n + 1)
        }
        popularKept = now to people
        return people
    }

    private companion object {
        const val FRESH = 6 * 3_600_000L
        const val KEEP = 14 * dayLength
        const val MOST_PAGES = 10
        const val SAMPLE = 20
    }
}
