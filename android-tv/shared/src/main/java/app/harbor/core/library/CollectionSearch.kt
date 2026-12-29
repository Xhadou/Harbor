package app.harbor.core.library

import app.harbor.tv.Meta

/** What the collection editor's own search shows (community-editor.tsx): the first two dozen, each title once. */
object CollectionSearch {
    enum class Kind { all, movies, series }

    const val most = 24

    /** Films first, then shows. Many films leave the shows half the places at least, where there are as many. */
    fun first(movies: List<Meta>, shows: List<Meta>): List<Meta> {
        val seen = HashSet<String>()
        val films = movies.filter { it.id.isNotEmpty() && seen.add(it.id) }
        val series = shows.filter { it.id.isNotEmpty() && seen.add(it.id) }
        val head = films.take(maxOf(most - series.size, most / 2))
        return head + series.take(most - head.size)
    }

    fun <T> of(kind: Kind, all: List<T>, isMovie: (T) -> Boolean): List<T> = when (kind) {
        Kind.all -> all
        Kind.movies -> all.filter(isMovie)
        Kind.series -> all.filterNot(isMovie)
    }
}
