package app.harbor.core.home

import app.harbor.tv.Meta

/** Home's row of what is like the title watched last: what it is made of, and where it stands (as on the iPhone). */
object Because {
    const val KEY = "because-you-watched"
    /** With fewer it says nothing, and the title before is tried. */
    const val LEAST = 5
    private const val TRIES = 3
    private const val MOST = 20

    /** The titles it can be about, from what was watched, newest first. */
    fun seeds(history: List<Meta>, held: (Meta) -> Boolean): List<Meta> = history.filterNot(held).distinctBy { it.id }.take(TRIES)

    fun picks(recommended: List<Meta>, seed: String, seen: (Meta) -> Boolean, held: (Meta) -> Boolean): List<Meta> {
        val out = recommended.filter { it.id != seed && !held(it) && !seen(it) }.distinctBy { it.id }
        return if (out.size < LEAST) emptyList() else out.take(MOST)
    }

    /** Where the profile hasn't placed it: after the first row of titles that isn't numbered. */
    fun place(rows: List<ShelfRow>, look: HomeArrangement): List<ShelfRow> {
        val mine = rows.firstOrNull { it.id == KEY }
        if (mine == null || KEY in look.order) return rows
        val out = rows - mine
        val first = out.indexOfFirst { !it.isFolders && !it.ranked }
        val at = if (first < 0) out.size else first + 1
        return out.take(at) + mine + out.drop(at)
    }
}
