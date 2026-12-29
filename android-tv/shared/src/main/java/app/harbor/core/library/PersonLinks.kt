package app.harbor.core.library

// Where a person's facts lead (person-meta-links.tsx): IMDb's lists of who else was born then, or there.

val PersonPage.sameDay: String?
    get() {
        val p = born.orEmpty().split('-').mapNotNull { it.toIntOrNull() }
        if (p.size != 3 || p[1] !in 1..12 || p[2] !in 1..31) return null
        return "https://www.imdb.com/search/name/?birth_monthday=${p[1]}-${p[2]}"
    }

val PersonPage.samePlace: String?
    get() = place?.takeIf { it.isNotBlank() }?.let { "https://www.imdb.com/search/name/?birth_place=" + java.net.URLEncoder.encode(it, "UTF-8") }

/** Pictures from what they are known for, for the top of the People page. */
val PersonPage.stills: List<String> get() = knownFor.mapNotNull { it.meta.background }.distinct().take(5)

/** TMDB's score, where it has one. */
val PersonCredit.listed: Double? get() = title.score.takeIf { it > 0 }

/** Those a list has, for the way to them; one alone is no use (people-tier-band.tsx `presentBands`). */
fun PeopleBand.Companion.present(people: List<RankedPerson>): List<Pair<PeopleBand, Int>> {
    val all = PeopleBand.entries.mapNotNull { b -> people.firstOrNull { PeopleBand.of(it.rank) == b }?.let { b to it.id } }
    return if (all.size < 2) emptyList() else all
}
