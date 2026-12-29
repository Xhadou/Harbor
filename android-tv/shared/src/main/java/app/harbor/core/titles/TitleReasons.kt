package app.harbor.core.titles

import app.harbor.tv.Meta
import kotlinx.serialization.Serializable

/** A film several of the same people behind the camera made (wikidata-graph.ts). */
@Serializable
data class SharedCrewFilm(val tmdb: Int, val name: String, val shared: Int, val who: List<String>) {
    val id: String get() = "tmdb:movie:$tmdb"
}

/** Why a title stands among those like it (use-graph-reasons.ts). */
data class TitleReason(val why: Why, /** The work, or who they are. */ val detail: String?, val rank: Int) {
    sealed interface Why {
        data object Source : Why
        data class Crew(val shared: Int) : Why
    }

    companion object {
        /** By the titles' ids. People weigh more than a book. */
        fun of(family: Adaptation?, crew: List<SharedCrewFilm>): Map<String, TitleReason> {
            val out = mutableMapOf<String, TitleReason>()
            for (v in family?.versions.orEmpty()) out[v.id] = TitleReason(Why.Source, family?.title, 1)
            for (f in crew) out[f.id] = TitleReason(Why.Crew(f.shared), f.who.joinToString(", "), 100 + f.shared)
            return out
        }

        /** The ones with a reason first, in each of the two lists a row is joined of. */
        fun ordered(all: List<Meta>, first: Int, reasons: Map<String, TitleReason>): List<Meta> {
            if (reasons.isEmpty()) return all
            val cut = first.coerceIn(0, all.size)
            return listOf(all.subList(0, cut), all.subList(cut, all.size)).flatMap { l -> l.sortedByDescending { reasons[it.id]?.rank ?: 0 } }
        }
    }
}
