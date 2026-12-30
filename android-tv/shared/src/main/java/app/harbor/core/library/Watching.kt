package app.harbor.core.library

import app.harbor.tv.Meta
import app.harbor.tv.Video
import app.harbor.tv.isoMs

/** Where a profile's marks are written: Stremio's library, its own record in the vault, or both. */
interface WatchedWriter {
    /** All of them in one write; false when it didn't arrive. */
    suspend fun episodes(m: Meta, episodes: List<Pair<Int, Int>>, on: Boolean): Boolean
    suspend fun film(m: Meta, on: Boolean): Boolean
    /** Off Continue Watching, under every id the title has; false when it didn't arrive. */
    suspend fun forgetPlace(ids: List<String>, dropped: Boolean): Boolean
}

/** Marking watched: a season, "up to here" and everything released each go as one write. */
class WatchingDesk(private val writer: WatchedWriter, private val now: () -> Long = System::currentTimeMillis) {
    private fun out(v: Video) = v.released?.let(::isoMs)?.let { it <= now() } ?: true

    private suspend fun write(m: Meta, list: List<Video>, on: Boolean): Set<String>? {
        if (list.isEmpty()) return emptySet()
        return if (writer.episodes(m, list.map { it.season to it.episode }, on)) list.map { it.key }.toSet() else null
    }

    /** The keys that changed, null when it couldn't be saved. */
    suspend fun episode(m: Meta, v: Video, on: Boolean) = write(m, listOf(v), on)
    suspend fun season(m: Meta, season: Int, on: Boolean) = write(m, m.videos.filter { it.season == season && (!on || out(it)) }, on)
    /** Every released episode of the seasons before it and of its own, specials left alone. */
    suspend fun upTo(m: Meta, v: Video) = write(
        m, m.videos.filter { out(it) && (it.season to it.episode).let { (s, e) -> if (v.season == 0) s == 0 && e <= v.episode else s > 0 && (s < v.season || s == v.season && e <= v.episode) } }, true,
    )
    suspend fun allReleased(m: Meta) = write(m, m.videos.filter { it.season > 0 && out(it) }, true)
    suspend fun noneReleased(m: Meta) = write(m, m.videos.filter { it.season > 0 && out(it) }, false)
    suspend fun film(m: Meta, on: Boolean): Boolean = writer.film(m, on)
}

/** What couldn't be done of dropping a show, and what was. */
data class DropLeft(val done: List<String> = emptyList(), val failed: List<String> = emptyList(), val missing: List<String> = emptyList(), val notSaved: Boolean = false)

/** One tracker's answer to a drop. */
data class DropOutcome(val service: String, val result: Result) {
    enum class Result { dropped, failed, missing }
}

/** A dropped show leaves Continue Watching, then is dropped on the trackers it stands on. Null when all of it was done. */
suspend fun drop(ids: List<String>, writer: WatchedWriter, trackers: suspend () -> List<DropOutcome>): DropLeft? {
    if (!writer.forgetPlace(ids.distinct(), dropped = true)) return DropLeft(notSaved = true)
    val outcomes = trackers()
    fun of(r: DropOutcome.Result) = outcomes.filter { it.result == r }.map { it.service }
    if (of(DropOutcome.Result.dropped).size == outcomes.size) return null
    return DropLeft(of(DropOutcome.Result.dropped), of(DropOutcome.Result.failed), of(DropOutcome.Result.missing))
}
