package app.harbor.core.library

import kotlin.random.Random

/** "Surprise me" on Discover: one of what the page has, never the same twice in a row. */
class SurprisePick {
    private var last: String? = null

    fun <T> next(list: List<T>, numbers: Random = Random.Default, id: (T) -> String): T? {
        val others = list.filter { id(it) != last }
        val pick = others.ifEmpty { list }.randomOrNull(numbers)
        last = pick?.let(id)
        return pick
    }

    companion object {
        const val hidesKey = "harbor.discover.surprise.hide-watched-movies.v1"

        /** Shows stay: that they were begun or seen says nothing of the next evening. */
        fun <T> eligible(pool: List<T>, hidesWatched: Boolean, id: (T) -> String, watched: (T) -> Boolean): List<T> {
            val seen = HashSet<String>()
            return pool.filter { seen.add(id(it)) && !(hidesWatched && watched(it)) }
        }
    }
}
