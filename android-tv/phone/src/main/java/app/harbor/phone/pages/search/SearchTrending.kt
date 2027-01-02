package app.harbor.phone.pages.search

import app.harbor.tv.Meta

/** What the numbered row before a search holds: what is watched this week, films and shows in turn (the iPhone's `SearchTrending`). */
object SearchTrending {
    private const val MOST = 10

    /** The pills before anything is typed only narrow the row: without a row there are none. */
    fun pills(offered: List<SearchScope>, movies: List<Meta>, shows: List<Meta>, held: Set<Held>): List<SearchScope> =
        if (mix(movies, shows, SearchScope.all, held).isEmpty()) emptyList() else offered.filter { it != SearchScope.people }

    fun mix(movies: List<Meta>, shows: List<Meta>, scope: SearchScope, held: Set<Held>): List<Meta> {
        val films = if (scope == SearchScope.shows) emptyList() else movies
        val series = if (scope == SearchScope.movies) emptyList() else shows
        val out = LinkedHashMap<String, Meta>()
        for (i in 0 until maxOf(films.size, series.size)) {
            for (t in listOfNotNull(films.getOrNull(i), series.getOrNull(i))) {
                if (out.size < MOST && !t.heldBy(held)) out.putIfAbsent(t.id, t)
            }
        }
        return out.values.toList()
    }
}

/** A picked pill stays while the words change; an emptied field starts over. */
fun SearchScope.after(typed: String): SearchScope = if (typed.isBlank()) SearchScope.all else this
