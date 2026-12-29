package app.harbor.core.titles

import app.harbor.tv.Meta

/** The film a collection's card plays (card-preview/collection-pick.ts). */
object CollectionPick {
    /**
     * The first released film not watched yet, or the first where none or all of them have been.
     * Kotlin's Meta has no release day, so it is asked for.
     */
    fun film(parts: List<Meta>, today: String, released: (Meta) -> String?, watched: (Meta) -> Boolean): Meta? {
        val out = parts.filter { m -> released(m)?.takeIf { it.isNotEmpty() }?.let { it.take(10) <= today } ?: false }
        return out.firstOrNull { !watched(it) } ?: out.firstOrNull()
    }

    /** "2001–2011" for a collection's films, or the one year they share. */
    fun years(parts: List<Meta>): String? {
        val years = parts.mapNotNull { it.releaseInfo?.take(4)?.toIntOrNull() }.filter { it > 0 }
        if (years.isEmpty()) return null
        val from = years.min()
        val to = years.max()
        return if (from == to) "$from" else "$from–$to"
    }
}
