package app.harbor.core.streams

import java.util.concurrent.ConcurrentHashMap
import java.util.stream.IntStream
import kotlinx.serialization.json.JsonPrimitive

/** What a debrid service said about the sources: which it holds, and which are in the viewer's library. */
data class DebridHoldings(
    val slug: DebridSlug,
    /** Lowercase info hashes the service has cached. */
    val cachedHashes: Set<String> = emptySet(),
    /** Lowercase info hashes in the viewer's own library there. */
    val libraryHashes: Set<String> = emptySet(),
)

data class PipelineInput(
    val trust: TrustOptions? = null,
    val score: ScoreOptions,
    val debrids: List<DebridHoldings> = emptyList(),
    val isAnime: Boolean = false,
    val animeAbsoluteEpisode: Double? = null,
    val animeEpisodeAliases: List<Double>? = null,
    val animeEpisodeCoordinates: List<Pair<Double, Double>>? = null,
    val animeSplitPart: Int? = null,
    /** Whether the viewer ranked their addons, so that order outweighs the score. */
    val priorityActive: Boolean = false,
    /** The browser build prefers AAC for what it plays itself; the app does not. */
    val preferAAC: Boolean = false,
)

data class PipelineResult(val picker: RankedPicker, val rejected: List<Rejection>)

/** Sources as fetched in, ranked out: parse, drop what cannot be right, score, order, pick. */
object StreamPipeline {
    private const val gib = 1_073_741_824.0

    /**
     * Two results with the same playback are one; the first stands, and later ones only add their `sources`.
     * A result with no playback identity is never a duplicate. The same link from two installed addons is
     * kept twice, so that each addon's tab shows it.
     */
    fun mergeAndDedupe(library: List<AddonStream>, addons: List<AddonStream>): List<AddonStream> {
        val order = mutableListOf<AddonStream>()
        val index = HashMap<String, Int>()
        for (s in library + addons) {
            val key = (StreamIdentity.key(s) as? StreamKey.Key)?.let {
                StreamIdentity.stringify(JsonPrimitive(s.addonUrl), JsonPrimitive(s.addonId), JsonPrimitive(it.text))
            }
            val i = key?.let(index::get)
            if (i == null) {
                if (key != null) index[key] = order.size
                order += s.copy(contributors = listOf(AddonStream.Contributor(s.addonId, s.addonName)))
            } else if (!s.sources.isNullOrEmpty()) {
                order[i] = order[i].copy(sources = (order[i].sources.orEmpty() + s.sources).distinct())
            }
        }
        return order
    }

    /** What was read of a source, for the next look at the same list: it is drawn again with every answer that comes. */
    private val known = ConcurrentHashMap<AddonStream, ParsedStream>()
    private const val mostKnown = 4_000

    /** Reading is most of the work, and one source has nothing to do with the next: every core takes some. */
    private fun read(all: List<AddonStream>): List<ParsedStream> {
        if (known.size > mostKnown) known.clear()
        val out = arrayOfNulls<ParsedStream>(all.size)
        IntStream.range(0, all.size).parallel().forEach { i ->
            val s = all[i]
            out[i] = (known[s] ?: StreamParser.parse(s).also { known[s] = it }).copy(ordinal = i)
        }
        return out.map { it!! }
    }

    private fun applyDebridFlags(parsed: List<ParsedStream>, debrids: List<DebridHoldings>): List<ParsedStream> {
        if (debrids.isEmpty()) return parsed
        return parsed.map { s ->
            val hash = s.infoHash?.takeIf { it.isNotEmpty() }?.let(JS::lowercased) ?: return@map s
            val inLibrary = debrids.filter { hash in it.libraryHashes }.associate { it.slug to true }
            val held = debrids.filter { hash in it.cachedHashes }.associate { it.slug to true } + inLibrary
            if (held.isEmpty()) s
            else s.copy(cached = s.cached + held, inLibrary = s.inLibrary + inLibrary, cacheVerified = s.cacheVerified + held)
        }
    }

    private fun animeEpisodeFilter(parsed: List<ParsedStream>, input: PipelineInput): TrustResult {
        val expected = input.animeAbsoluteEpisode
        if (input.trust?.disabled == true || !input.isAnime || expected == null) return TrustResult(parsed, emptyList())
        val valid = setOf(expected) + input.animeEpisodeAliases.orEmpty().filter { it.isFinite() && it >= 1 }
        val (keep, drop) = AnimeCore.partitionByExactEpisode(
            parsed, valid, input.animeEpisodeCoordinates, input.animeSplitPart, input.trust?.expectedTitles,
        )
        return TrustResult(keep, drop.map { Rejection(it, "anime-episode-mismatch:${it.episode ?: "null"}-vs-${JS.string(expected)}") })
    }

    // Early leaks

    private fun hasRescuableReason(r: String): Boolean = r.startsWith("fresh-cinema-fake") || r.startsWith("new-release-stub")

    /** A fresh cinema release that several different uploaders carry at the same size is real, not a fake. */
    private fun corroboratedLeaks(rejected: List<Rejection>, trust: TrustOptions, clock: StreamClock): List<ParsedStream> {
        val released = trust.releaseDate?.let(clock::parse) ?: return emptyList()
        val days = (clock.nowMilliseconds - released) / 86_400_000
        if (days <= -90 || days >= 60) return emptyList()
        return rejected.filter { hasRescuableReason(it.reason) }.map { it.stream }
            .filter { it.size != null && it.size >= (if (it.resolution == Resolution.k4) 2.5 * gib else gib) }
            .filter { it.resolution == Resolution.p1080 || it.resolution == Resolution.k4 }
            .groupBy { it.resolution to JS.round(it.size!! / gib * 4) }.values
            .filter { same -> same.size >= 3 || same.mapNotNull { it.releaseGroupNormalized?.ifEmpty { null } }.distinct().size >= 2 }
            .flatten()
    }

    // Run

    /**
     * Everything the pipeline does once the addons have answered. `library` are sources from the viewer's
     * own debrid libraries; they come first and win a tie with an addon's copy.
     */
    fun run(library: List<AddonStream> = emptyList(), addons: List<AddonStream>, input: PipelineInput, clock: StreamClock): PipelineResult {
        fun rank(streams: List<ParsedStream>): RankedPicker = StreamScoring.rankAndPick(
            StreamScoring.scoreAll(streams, input.score, clock), input.score.activeDebrids, input.preferAAC, input.score.respectAddonOrder == true,
        )

        val read = read(mergeAndDedupe(library, addons))
        val anime = animeEpisodeFilter(if (input.isAnime) AnimeFilenames.enhance(read) else read, input)
        val trust = input.trust ?: TrustOptions()
        val trusted = StreamTrust.apply(applyDebridFlags(anime.keep, input.debrids), trust, clock)

        var picker = rank(trusted.keep)
        var rejected = trusted.rejected
        val rescued = corroboratedLeaks(rejected, trust, clock)
        if (rescued.isNotEmpty()) {
            picker = rank(picker.all.map { it.parsed } + rescued)
            val back = rescued.mapTo(HashSet()) { it.ordinal }
            rejected = rejected.filter { it.stream.ordinal !in back }
        }
        return PipelineResult(StreamPriority.apply(picker, input.priorityActive, input.score.activeDebrids), rejected + anime.rejected)
    }
}
