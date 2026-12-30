package app.harbor.core.home

object CuratedHome {
    /** These stand whole whatever other rows show. */
    val repeating = setOf("tmdb-now-playing", "tmdb-on-the-air")
    /** Given a TorBox key, Torrentio adds the user's own TorBox torrents as a catalogue: not something to browse. */
    val leftOut = setOf("torrentio-torbox-torrents")
    /** The words that belong to every catalogue's name and tell none apart. */
    private val common = setOf("movies", "movie", "series", "shows", "show", "tv")

    fun plain(name: String): String {
        val words = name.lowercase().split(Regex("[^\\p{L}\\p{N}]+")).filter { it.isNotEmpty() }
        return words.filter { it !in common }.ifEmpty { words }.joinToString(" ")
    }

    /** Which addon catalogues show: not one named like a row Home has already, nor the same list twice. */
    fun fresh(catalogues: List<Triple<String, String, String>>, beside: List<Pair<String, String>>): Set<String> {
        val taken = beside.mapTo(HashSet()) { (name, type) -> "$type|${plain(name)}" }
        return catalogues.filter { (_, name, type) -> taken.add("$type|${plain(name)}") }.mapTo(LinkedHashSet()) { it.first }
    }

    /**
     * Later rows without what earlier ones show; one left with fewer than four is no row at all.
     * `whole` is given back untouched, though what it shows counts as shown.
     */
    fun <T> apart(rows: List<T>, id: (T) -> List<String>, whole: (T) -> Boolean, keep: (T, Set<String>) -> T): List<T> {
        val seen = HashSet<String>()
        return rows.mapNotNull { r ->
            val ids = id(r).take(20)
            if (whole(r)) {
                seen.addAll(ids)
                return@mapNotNull r
            }
            val mine = ids.filter { it !in seen }
            if (mine.size < 4) return@mapNotNull null
            val out = if (mine.size == ids.size) r else keep(r, seen.toSet())
            seen.addAll(mine)
            out
        }
    }
}
