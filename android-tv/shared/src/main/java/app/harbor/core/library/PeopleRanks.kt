package app.harbor.core.library

import app.harbor.core.base.tr
import app.harbor.core.base.trKey
import app.harbor.tv.Meta
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull

/** The lists the People page switches between, as Harbor's service publishes them every week. */
enum class PeopleSource(private val key: String, private val aboutKey: String) {
    trending(trKey("Trending"), trKey("People from the week's hottest titles, weighted by what is being talked about.")),
    tmdb(trKey("Top on TMDB"), trKey("Steady popularity across TMDB right now.")),
    consensus(trKey("Consensus"), trKey("A blend of the sources above by percentile. Degrades gracefully when one is missing."));

    val label: String get() = tr(key)
    val about: String get() = tr(aboutKey)
}

enum class PeopleDepartment(val raw: String, private val one_: String, private val many: String) {
    acting("Acting", trKey("Actor"), trKey("Actors")), directing("Directing", trKey("Director"), trKey("Directors")),
    production("Production", trKey("Producer"), trKey("Producers")), writing("Writing", trKey("Writer"), trKey("Writers"));

    /** The tab, and one of its people. */
    val label: String get() = tr(many)
    val one: String get() = tr(one_)
}

/** Someone in one of the lists (harbor-rank.ts `PersonRankEntry`). */
data class RankedPerson(
    val id: Int,
    val rank: Int,
    val name: String,
    val photo: String? = null,
    val department: PeopleDepartment,
    val knownFor: List<Meta> = emptyList(),
    /** Against last week's list, up positive; null on the list itself means there was none to compare with. */
    val movement: Movement? = null,
    /** The lists a blended place came from. */
    val blend: List<PeopleSource> = emptyList(),
    val country: String? = null,
    val genres: List<String> = emptyList(),
    val genreScores: Map<String, Double>? = null,
) {
    sealed interface Movement {
        data object New : Movement
        data class Moved(val by: Int) : Movement
    }

    companion object {
        /** As the service writes it. */
        fun from(e: JsonElement, place: Int, department: PeopleDepartment): RankedPerson? {
            val o = e.jObj() ?: return null
            val id = o["id"].jInt() ?: return null
            val name = o["name"].jFull() ?: return null
            val known = o["knownFor"].jList().mapNotNull { k ->
                work(k, k.jAt("title").jFull(), k.jAt("mediaType").jText(), k.jAt("posterPath").jFull(), k.jAt("releaseInfo").jFull())
            }.distinctBy { it.id }
            val delta = o["delta"]
            return RankedPerson(
                id, o["rank"].jInt() ?: place, name, o["profilePath"].jFull()?.let { imageUrl(it, "w342") }, department, known,
                delta.jInt()?.let { Movement.Moved(it) } ?: if (delta == JsonNull) Movement.New else null,
                (o["blendSources"].jStrings() ?: emptyList()).mapNotNull { s -> PeopleSource.entries.firstOrNull { it.name == s } },
                o["country"].jFull(), o["genres"].jStrings() ?: emptyList(),
                o["genreScores"].jObj()?.mapValues { it.value.jDouble() ?: 0.0 },
            )
        }

        /** As TMDB's own list gives them (rankings.tsx): nobody without a well-known work, or with an adult one. */
        fun fromTmdb(e: JsonElement): RankedPerson? {
            val id = e.jAt("id").jInt() ?: return null
            val name = e.jAt("name").jFull() ?: return null
            if (e.jAt("adult").jBool() == true) return null
            val raw = e.jAt("known_for_department").jText()
            val department = PeopleDepartment.entries.firstOrNull { it.raw == raw } ?: return null
            val works = e.jAt("known_for").jList()
            if (works.any { it.jAt("adult").jBool() == true } || works.none { (it.jAt("vote_count").jInt() ?: 0) >= 200 }) return null
            val known = works.mapNotNull { k ->
                work(
                    k, k.jAt("title").jFull() ?: k.jAt("name").jFull(), k.jAt("media_type").jText(), k.jAt("poster_path").jFull(),
                    (k.jAt("release_date").jFull() ?: k.jAt("first_air_date").jFull())?.take(4),
                )
            }.distinctBy { it.id }
            return RankedPerson(id, 0, name, e.jAt("profile_path").jFull()?.let { imageUrl(it, "w342") }, department, known)
        }

        private fun work(e: JsonElement, title: String?, kind: String?, poster: String?, year: String?): Meta? {
            val id = e.jAt("id").jLong() ?: return null
            if (title == null || (kind != "movie" && kind != "tv")) return null
            return Meta(id = "tmdb:$kind:$id", type = if (kind == "movie") "movie" else "series", name = title, poster = poster?.let { imageUrl(it, "w342") }, releaseInfo = year)
        }
    }
}

/** What the People page's bar cuts a list down to (people.tsx). */
data class PeopleFilter(val text: String = "", val genre: String? = null, val country: String? = null) {
    val isEmpty: Boolean get() = text.isBlank() && genre == null && country == null

    /** Those that fit, numbered again from 1. */
    operator fun invoke(people: List<RankedPerson>): List<RankedPerson> {
        if (isEmpty) return people
        val q = text.trim().lowercase()
        fun score(p: RankedPerson) = genre?.let { p.genreScores?.get(it) } ?: 0.0
        var out = people.filter { p ->
            when {
                q.isNotEmpty() && q !in p.name.lowercase() -> false
                country != null && p.country != country -> false
                genre == null -> true
                p.genreScores == null -> genre in p.genres
                else -> score(p) > 0
            }
        }
        if (genre != null) out = out.sortedByDescending(::score)
        return out.mapIndexed { i, p -> p.copy(rank = i + 1) }
    }

    companion object {
        val genres = listOf(
            "Action", "Adventure", "Animation", "Comedy", "Crime", "Documentary", "Drama", "Family", "Fantasy", "History", "Horror", "Music", "Mystery",
            "Romance", "Science Fiction", "Thriller", "War", "Western",
        )
    }
}

/** The parts a long list is divided into (people-tier-band.tsx). */
enum class PeopleBand(private val key: String) {
    ten(trKey("Top 10")), twentyFive("11-25"), fifty("26-50"), hundred("51-100"), rest("101+");

    val label: String get() = if (this == ten) tr(key) else key

    companion object {
        fun of(rank: Int): PeopleBand = when {
            rank <= 10 -> ten
            rank <= 25 -> twentyFive
            rank <= 50 -> fifty
            rank <= 100 -> hundred
            else -> rest
        }
    }
}

/** What the service says it has. */
data class PeopleManifest(val sources: List<PeopleSource>, val countries: List<Country>) {
    data class Country(val id: String, val name: String)

    companion object {
        fun from(json: JsonElement?): PeopleManifest? {
            val sources = json.jAt("sources").jStrings() ?: return null
            if (json.jAt("departments") !is kotlinx.serialization.json.JsonArray) return null
            return PeopleManifest(
                sources.mapNotNull { s -> PeopleSource.entries.firstOrNull { it.name == s } },
                json.jAt("countries").jList().mapNotNull { c -> c.jAt("iso").jFull()?.let { iso -> c.jAt("name").jFull()?.let { Country(iso, it) } } },
            )
        }
    }
}

/** `origin`: the service, a copy kept from before (it couldn't be reached), or TMDB asked directly. */
data class PeopleList(val people: List<RankedPerson>, val origin: Origin) {
    enum class Origin { service, kept, tmdb }
}
