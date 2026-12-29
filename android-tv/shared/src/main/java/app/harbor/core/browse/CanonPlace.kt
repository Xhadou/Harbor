package app.harbor.core.browse

import app.harbor.core.data.BundledLists
import app.harbor.core.data.CuratedList
import java.text.Collator

/** Where a kept list has a title: "Ranked #12" (canon.ts). */
data class CanonPlace(val list: CuratedList, val place: Int?) {
    val id: String get() = list.id

    /** A film about the list, where it is about this title. */
    val companion: CuratedList.Companion? get() = list.companion?.takeIf { it.forRank == null || it.forRank == place }
    val isSpine: Boolean get() = list.ordering == CuratedList.Ordering.Spine

    private val ranked: Boolean get() = list.ordering == CuratedList.Ordering.Ranked && place != null

    companion object {
        /** A place says more than being listed, and a poll's more than a spine number; four at most. */
        internal fun ordered(all: List<CanonPlace>): List<CanonPlace> {
            val curators = Collator.getInstance()
            return all.sortedWith { a, b ->
                when {
                    a.ranked != b.ranked -> if (a.ranked) -1 else 1
                    a.ranked -> a.place!!.compareTo(b.place!!)
                    (a.place == null) != (b.place == null) -> if (a.place != null) -1 else 1
                    else -> curators.compare(a.list.curator, b.list.curator)
                }
            }.take(4)
        }
    }
}

/** The lists a title is on. Festivals' winners aren't among them: they have a prize of their own. */
suspend fun BundledLists.places(imdb: String, series: Boolean): List<CanonPlace> = CanonPlace.ordered(
    lists().mapNotNull { l ->
        if (l.isOfShows != series || l.ordering == CuratedList.Ordering.Awarded) null
        else if (l.ordering == CuratedList.Ordering.Spine) l.spine(imdb)?.let { CanonPlace(l, it) }
        else items(l).firstOrNull { it.imdb == imdb }?.let { CanonPlace(l, it.rank) }
    },
)
