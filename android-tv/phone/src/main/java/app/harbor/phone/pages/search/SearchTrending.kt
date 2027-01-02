package app.harbor.phone.pages.search

import app.harbor.tv.Meta

/** What the numbered row before a search holds: what is watched this week, films and shows in turn (the iPhone's `SearchTrending`). */
object SearchTrending {
    private const val MOST = 10

    /** The two lists, with what might be seen when they were fetched. */
    data class Lists(val rules: String = "", val movies: List<Meta> = emptyList(), val shows: List<Meta> = emptyList()) {
        /** As they are under [now]: after other rules, nothing. */
        fun under(now: String): Lists = if (rules == now) this else Lists(now)

        /** A fetch that fails keeps what was fetched under the same rules. */
        fun taking(movies: List<Meta>, shows: List<Meta>, now: String): Lists =
            if (movies.isEmpty() && shows.isEmpty()) under(now) else Lists(now, movies, shows)
    }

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

/** A picked pill whose kind got locked leaves everything. */
fun SearchScope.within(offered: List<SearchScope>): SearchScope = if (this in offered) this else SearchScope.all
