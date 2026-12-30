package app.harbor.core.picker

import app.harbor.core.streams.DebridSlug
import app.harbor.core.streams.ParsedStream
import app.harbor.core.streams.Resolution
import app.harbor.core.streams.ScoredStream
import kotlin.math.max

// Harbor's pick from a list of sources and why (play-picker/modern/modern-rules.ts), and what was left out.

sealed interface PickReason {
    data object PlayedLast : PickReason
    data class Library(val services: List<String>) : PickReason
    data class Cached(val services: List<String>) : PickReason
    data object AddonCached : PickReason

    /** The service that would have to fetch it first, if one can. */
    data class NotCached(val service: String?) : PickReason
    data object Peers : PickReason
    data class MostSeeders(val resolution: Resolution) : PickReason
    data object ExactEpisode : PickReason
    data object Batch : PickReason
    data class Hdr(val formats: List<String>) : PickReason
}

/** A service the profile has a key for, as far as the picker is concerned. */
data class PickDebrid(
    val slug: DebridSlug,
    val name: String,
    /** Whether it can be told to fetch what it does not have. */
    val queues: Boolean,
)

data class WantedEpisode(
    val season: Int?,
    val episode: Int,
    val absolute: Int? = null,
    /** An anime is a season by itself, whatever a file calls it. */
    val anySeason: Boolean = false,
)

object SourcePick {
    /**
     * The preferred one when it is in the list, else the first as ranked: of those that play and have not
     * failed, else of those that play, else a page. What this phone (`here`) can't show comes after what it can.
     */
    fun pick(
        list: List<ScoredStream>, preferred: ScoredStream?, ranked: List<ScoredStream>, failed: Set<ScoredStream> = emptySet(), here: PlayableHere? = null,
    ): ScoredStream? {
        val there = list.toHashSet()
        val order = (listOfNotNull(preferred) + ranked).filter { it in there }
        fun plays(s: ScoredStream) = !s.stream.opensPage
        fun shows(s: ScoredStream) = here?.check(s.parsed)?.plays != false
        return order.firstOrNull { plays(it) && it !in failed && shows(it) } ?: order.firstOrNull { plays(it) && it !in failed }
            ?: order.firstOrNull(::plays) ?: order.firstOrNull()
    }

    /** From facts of the source and never from the ranking's codes; three at most. */
    fun reasons(
        pick: ScoredStream, list: List<ScoredStream>, episode: WantedEpisode?, playedLast: Boolean, debrids: List<PickDebrid>, streamsPeers: Boolean,
    ): List<PickReason> {
        val last = if (playedLast) PickReason.PlayedLast else null
        if (pick.stream.opensPage) return listOfNotNull(last)
        val own = if (episode != null) episodeReason(pick.parsed, episode) else pick.parsed.hdrFormat?.let { PickReason.Hdr(SourceTable.hdrNames(it)) }
        return listOfNotNull(last, availability(pick.parsed, debrids, streamsPeers), seeders(pick, list), own).take(3)
    }

    private fun availability(p: ParsedStream, debrids: List<PickDebrid>, streamsPeers: Boolean): PickReason? {
        debrids.filter { p.inLibrary[it.slug] == true }.map { it.name }.ifEmpty { null }?.let { return PickReason.Library(it) }
        debrids.filter { p.cached[it.slug] == true }.map { it.name }.ifEmpty { null }?.let { return PickReason.Cached(it) }
        if (SourceTable.isCachedAnywhere(p)) return PickReason.AddonCached
        if (SourceTable.isReadyLink(p.stream)) return null
        debrids.firstOrNull { it.queues }?.let { return PickReason.NotCached(it.name) }
        return if (streamsPeers) PickReason.Peers else PickReason.NotCached(null)
    }

    private fun seeders(pick: ScoredStream, list: List<ScoredStream>): PickReason? {
        val lead = pick.parsed.seeders?.takeIf { it > 0 } ?: return null
        val resolution = SourceTable.resolution(pick.parsed) ?: return null
        val rivals = list.filter { it != pick && SourceTable.resolution(it.parsed) == resolution }
        return if (rivals.isEmpty() || rivals.any { (it.parsed.seeders ?: 0.0) > lead }) null else PickReason.MostSeeders(resolution)
    }

    private fun episodeReason(p: ParsedStream, wanted: WantedEpisode): PickReason? {
        if (p.seasonPack) return PickReason.Batch
        val episode = p.episode ?: return null
        if (p.episodeEnd != null && p.episodeEnd > episode) return null
        val sameSeason = wanted.anySeason || p.season == null || wanted.season == null || p.season == wanted.season
        return if (episode == wanted.absolute || (episode == wanted.episode && sameSeason)) PickReason.ExactEpisode else null
    }

    /** `changed`: the list has moved on from what is shown. */
    data class Held<T>(val rows: List<T>, val changed: Boolean)

    /** A row takes its source's newest form; one the search dropped stays, so that it still plays. */
    fun <T> hold(shown: List<T>, incoming: List<T>, holding: Boolean, id: (T) -> String): Held<T> {
        if (!holding) return Held(incoming, false)
        val drawn = shown.toHashSet()
        val still = incoming.toHashSet()
        val fresh = incoming.filter { it !in drawn }.groupBy(id).mapValues { ArrayDeque(it.value) }
        val rows = shown.map { row -> if (row in still) row else fresh[id(row)]?.removeFirstOrNull() ?: row }
        return Held(rows, incoming.map(id) != shown.map(id))
    }

    /**
     * The same where every row's place counts from the top: what is new goes under the rows, and waits
     * there for its own place.
     */
    fun <T> growing(shown: List<T>, incoming: List<T>, holding: Boolean, id: (T) -> String): Held<T> {
        val kept = hold(shown, incoming, holding, id)
        if (!holding) return kept
        val there = shown.mapTo(HashSet(), id)
        val rows = kept.rows + incoming.filter { id(it) !in there }
        return Held(rows, rows.map(id) != incoming.map(id))
    }

    // What was left out

    private val prefixes = listOf(
        "suspicious-extension:" to "sketchy files", "cinema-window-" to "cam rips", "size-too-large-" to "oversized", "year-mismatch" to "year mismatch",
        "season-mismatch" to "wrong episode", "episode-mismatch" to "wrong episode", "scam-score-" to "scam metadata",
    )

    /** The words for a reason the checks gave; a reason without any keeps its code. */
    fun label(reason: String): String = prefixes.firstOrNull { reason.startsWith(it.first) }?.second ?: when (reason) {
        "size-stub" -> "tiny stubs"
        "season-pack-no-file-idx" -> "season packs"
        "dead-torrent-zero-seeders" -> "dead torrents"
        "language-mismatch" -> "language"
        "trailer-or-extra" -> "trailers/extras"
        "movie-stub-too-small" -> "stub files"
        "title-mismatch" -> "wrong movie"
        else -> reason
    }

    data class LeftOut(val label: String, val count: Int)

    fun leftOut(reasons: List<String>): List<LeftOut> =
        reasons.groupBy(::label).map { LeftOut(it.key, it.value.size) }.sortedByDescending { it.count }

    /** A film so new that what was found is mostly not it (picker-empty-ladder.tsx). */
    fun stillInCinemas(daysOut: Double?, reasons: List<String>, found: Int): Boolean {
        if (daysOut == null || daysOut < -30 || daysOut >= 90 || found <= 0) return false
        val trash = reasons.count { r ->
            r == "dead-torrent-zero-seeders" || listOf("cinema-window-", "scam-score-", "size-too-small-", "suspicious-extension:").any(r::startsWith)
        }
        return trash >= max(3, found / 2)
    }
}
