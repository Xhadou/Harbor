package app.harbor.core.library

import app.harbor.core.base.tr
import app.harbor.core.base.trKey
import app.harbor.tv.Meta
import app.harbor.tv.Tmdb
import java.text.Collator
import kotlin.math.log2
import kotlinx.serialization.json.JsonElement

/** A TMDB card with what the lists are ordered by. `kind` is "movie" or "tv". */
data class BrowseTitle(
    val meta: Meta,
    val kind: String,
    val number: Int,
    val releaseDate: String? = null,
    val popularity: Double = 0.0,
    val votes: Int = 0,
    val score: Double = 0.0,
    val adult: Boolean = false,
) {
    companion object {
        /** `english` stands in for a name TMDB had no translation of. */
        fun from(e: JsonElement, kind: String, english: String? = null): BrowseTitle? {
            var meta = tmdbCard(e, kind) ?: return null
            val original = e.jAt(if (kind == "movie") "original_title" else "original_name").jFull()
            if (english != null && meta.name == original) meta = meta.copy(name = english)
            return BrowseTitle(
                meta, kind, e.jAt("id").jInt() ?: return null,
                e.jAt(if (kind == "movie") "release_date" else "first_air_date").jFull(),
                e.jAt("popularity").jDouble() ?: 0.0, e.jAt("vote_count").jInt() ?: 0, e.jAt("vote_average").jDouble() ?: 0.0, e.jAt("adult").jBool() ?: false,
            )
        }
    }
}

/** One title a person worked on, and as what (tmdb-people.ts `PersonCredit`). */
data class PersonCredit(
    val title: BrowseTitle,
    val character: String? = null,
    val job: String? = null,
    val department: String? = null,
    /** How many episodes they were in; a film has none. */
    val episodes: Int? = null,
    /** Their place in the cast, 0 first. */
    val order: Int? = null,
) {
    val meta: Meta get() = title.meta
    val id: String get() = "$media:${job.orEmpty()}"
    /** What stands under the card. */
    val role: String? get() = character ?: job
    val media: String get() = "${title.kind}:${title.number}"
    val isShow: Boolean get() = title.kind == "tv"

    /** person-utils.ts `isCameoOrGuest`. */
    val isCameo: Boolean get() = Tmdb.cameo(character.orEmpty(), isShow, episodes ?: 0)

    /** person-utils.ts `notableScore`: how well known the title is, and how much of it was theirs. */
    val notable: Double
        get() {
            val votes = title.votes.toDouble()
            val lead = order?.let { it < 5 } ?: false
            if (!isShow) return votes * if (lead) 1.25 else 1.0
            val eps = (episodes ?: 0).toDouble()
            return if (eps < 3) votes * 0.25 else votes * minOf(4.5, 1 + log2(eps / 2)) * (if (lead) 1.4 else 1.0)
        }

    val voteFloor: Int get() = if (isShow) showVotes else filmVotes
    val proven: Boolean get() = title.score > 0 && title.votes >= voteFloor

    /** The score, drawn towards `prior` the fewer the votes are. */
    fun weighted(prior: Double): Double {
        val m = voteFloor.toDouble()
        val v = maxOf(0, title.votes).toDouble()
        return v / (v + m) * title.score + m / (v + m) * prior
    }

    companion object {
        /** Fewer votes than this say nothing about how good a title is. */
        const val filmVotes = 200
        const val showVotes = 100

        fun from(e: JsonElement, english: String? = null): PersonCredit? {
            val kind = e.jAt("media_type").jText()?.takeIf { it == "movie" || it == "tv" } ?: return null
            val t = BrowseTitle.from(e, kind, english) ?: return null
            return PersonCredit(t, e.jAt("character").jFull(), e.jAt("job").jFull(), e.jAt("department").jFull(), e.jAt("episode_count").jInt(), e.jAt("order").jInt())
        }
    }
}

enum class FilmographySort(private val key: String) {
    popularity(trKey("Popularity")), rating(trKey("Rating")), newest(trKey("Newest"));

    val label: String get() = tr(key)
}

/** The rows of a person's work, in the page's order (filmography-groups.ts). */
enum class FilmographyGroup(private val key: String, val jobs: Set<String> = emptySet()) {
    movies(trKey("Movies")),
    shows(trKey("TV Shows")),
    directing(trKey("Directing"), setOf("Director")),
    writing(trKey("Writing"), setOf("Writer", "Screenplay", "Story", "Teleplay", "Author", "Novel", "Original Story")),
    producing(trKey("Producing"), setOf("Producer", "Executive Producer")),
    cinematography(trKey("Cinematography"), setOf("Director of Photography", "Cinematography", "Cinematographer")),
    editing(trKey("Editing"), setOf("Editor", "Editing", "Supervising Editor")),
    productionDesign(trKey("Production Design"), setOf("Production Design", "Production Designer")),
    costume(trKey("Costume Design"), setOf("Costume Design", "Costume Designer")),
    otherCrew(trKey("Other Work"));

    val title: String get() = tr(key)

    companion object {
        /** The row that is the craft of someone TMDB knows for this department. */
        fun craft(department: String): FilmographyGroup? = when (department) {
            "Directing" -> directing
            "Writing" -> writing
            "Production" -> producing
            "Camera" -> cinematography
            "Editing" -> editing
            "Art" -> productionDesign
            "Costume & Make-Up" -> costume
            else -> null
        }
    }
}

/** A person's work, sorted and cut as the page's bar asks. */
class Filmography(cast: List<PersonCredit>, crew: List<PersonCredit>, sort: FilmographySort, minRating: Double) {
    data class Section(val group: FilmographyGroup, val credits: List<PersonCredit>) { val id: FilmographyGroup get() = group }

    /** The rows that hold something. */
    val sections: List<Section>
    /** How many credits there are, and how many of them clear the rating asked for. */
    val total: Int
    val shown: Int

    operator fun get(group: FilmographyGroup): List<PersonCredit> = sections.firstOrNull { it.group == group }?.credits.orEmpty()

    init {
        val credited = FilmographyGroup.entries.flatMap { it.jobs }.toSet()
        var all = 0
        var kept = 0
        val out = mutableListOf<Section>()
        for (group in FilmographyGroup.entries) {
            val list = when (group) {
                FilmographyGroup.movies -> cast.filter { !it.isShow }
                FilmographyGroup.shows -> cast.filter { it.isShow }
                FilmographyGroup.otherCrew -> {
                    val rest = crew.filter { it.job.orEmpty() !in credited }.distinct { it.id }
                    if (rest.size > 4) rest.take(24) else emptyList()
                }
                else -> crew.filter { it.job.orEmpty() in group.jobs }.distinct { it.id }
            }
            val fit = list.rated(minRating).sorted(sort)
            all += list.size
            kept += fit.size
            if (fit.isNotEmpty()) out.add(Section(group, fit))
        }
        sections = out
        total = all
        shown = kept
    }
}

// filmography-rank.ts and person-utils.ts.

/** Each once, the more popular entry standing in the first one's place. */
fun List<PersonCredit>.distinct(key: (PersonCredit) -> String): List<PersonCredit> {
    val out = LinkedHashMap<String, PersonCredit>()
    for (c in this) {
        val had = out[key(c)]
        if (had == null || had.title.popularity < c.title.popularity) out[key(c)] = c
    }
    return out.values.toList()
}

/** The average score, each title counting by its votes. */
val List<PersonCredit>.ratingPrior: Double
    get() {
        val rated = filter { it.title.score > 0 && it.title.votes > 0 }
        val votes = rated.sumOf { it.title.votes.toDouble() }
        return if (votes == 0.0) 0.0 else rated.sumOf { it.title.score * it.title.votes } / votes
    }

/** The best rated, of those with votes enough to tell. */
fun List<PersonCredit>.best(limit: Int): List<PersonCredit> {
    val known = filter { it.proven }
    val prior = known.ratingPrior
    val names = Collator.getInstance()
    return known.sortedWith(
        compareByDescending<PersonCredit> { it.weighted(prior) }.thenByDescending { it.title.votes }.thenComparator { a, b -> names.compare(a.meta.name, b.meta.name) },
    ).take(limit)
}

fun List<PersonCredit>.sorted(sort: FilmographySort): List<PersonCredit> = when (sort) {
    FilmographySort.popularity -> sortedByDescending { it.title.popularity }
    FilmographySort.newest -> sortedWith(compareByDescending<PersonCredit> { it.title.releaseDate?.take(4)?.toIntOrNull() ?: 0 }.thenByDescending { it.title.popularity })
    FilmographySort.rating -> {
        val prior = filter { it.proven }.ratingPrior
        sortedWith(
            compareByDescending<PersonCredit> { it.proven }.thenByDescending { if (it.proven) it.weighted(prior) else it.title.score }.thenByDescending { it.title.popularity },
        )
    }
}

fun List<PersonCredit>.rated(min: Double): List<PersonCredit> = if (min <= 0) this else filter { it.proven && it.title.score >= min }
