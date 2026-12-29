package app.harbor.core.streams

import kotlin.math.abs
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min

/** What the viewer's setup says should count for or against a source. */
data class ScoreOptions(
    val activeDebrids: List<DebridSlug>,
    val preferredLanguages: List<String>? = null,
    val bandwidthMbps: Double? = null,
    val releaseDate: String? = null,
    val mediaKind: MediaKind? = null,
    val runtimeMinutes: Double? = null,
    val inTheaters: Boolean? = null,
    val preferSingleAudioTrack: Boolean? = null,
    val preferAddonId: String? = null,
    val preferredReleaseGroup: String? = null,
    val respectAddonOrder: Boolean? = null,
)

/** What the whole list looks like, so one source can be judged against the rest. */
data class CorpusStats(
    val daysSinceRelease: Double?,
    val trustedTrackedFraction: Double,
    val theaterCaptureFraction: Double,
    val webishFraction: Double,
    val trustedTrackedCount: Int,
)

object StreamScoring {
    private const val trackingMinSeeders = 30.0
    private val easynews = Rx("easynews", "i")
    private val trustedAddon = Rx("mediafusion|comet|easynews|torrentio", "i")
    private val strongAddon = Rx("mediafusion|comet", "i")
    private val camMarker = Rx(
        """\b(?:cam|hdcam|hd[\s._-]?cam|tsrip|telesync|hdts|hd[\s._-]?ts|telecine|hd[\s._-]?tc|hc[\s._-]?hdrip|hc[\s._-]?cam|new[\s._-]?cam|cleancam|hqcam)\b""",
        "i",
    )
    private val lossyGroups = setOf("YTS", "YIFY", "YTSAG", "YTS-AG")
    private const val dayMs = 86_400_000.0
    private const val gib = 1_073_741_824.0

    private fun known(v: Double?): Double? = v?.takeIf(JS::truthy)

    // Pieces

    private fun tracked(s: ParsedStream, opts: ScoreOptions): Boolean =
        opts.activeDebrids.any { s.cached[it] == true } || s.url != null || (s.seeders ?: 0.0) >= trackingMinSeeders

    fun corpusStats(streams: List<ParsedStream>, opts: ScoreOptions, clock: StreamClock): CorpusStats {
        val tracked = streams.filter { tracked(it, opts) }
        val total = max(tracked.size, 1).toDouble()
        return CorpusStats(
            daysSinceRelease = Release(opts.releaseDate, clock).days,
            trustedTrackedFraction = tracked.size.toDouble() / max(streams.size, 1),
            theaterCaptureFraction = tracked.count { it.source.isTheaterCapture } / total,
            webishFraction = tracked.count { it.source == Source.webDL || it.source == Source.webRip || it.source == Source.bluRay || it.source == Source.bdRip } / total,
            trustedTrackedCount = tracked.size,
        )
    }

    /** The release date asked with, and how long ago that was. `days` is null when there is none, or it is no date. */
    private class Release(date: String?, clock: StreamClock) {
        val stated = !date.isNullOrEmpty()
        val days: Double? = if (date.isNullOrEmpty()) null else clock.parse(date)?.let { (clock.nowMilliseconds - it) / dayMs }

        /** The year as it is written, which is not always a date. */
        val year: Double? = date?.take(4)?.let(JS::parseInt)
    }

    internal fun resolutionPoints(s: ParsedStream): ScoreReason = ScoreReason(
        s.resolution.text,
        when (s.resolution) {
            Resolution.k4 -> 25.0
            Resolution.p1080 -> 20.0
            Resolution.p720 -> 8.0
            Resolution.p480 -> 2.0
            Resolution.sd -> 0.0
        },
    )

    fun tier(s: ParsedStream): Tier {
        if (s.source.isTheaterCapture || s.source == Source.scr) return Tier.rough
        return when (s.resolution) {
            Resolution.k4 -> when (s.hdrFormat) {
                null -> Tier.k4
                HDRFormat.dv, HDRFormat.dvHDR10 -> Tier.k4DV
                else -> Tier.k4HDR
            }
            Resolution.p1080 -> if (s.hdrFormat != null) Tier.p1080HDR else Tier.p1080
            Resolution.p720 -> Tier.p720
            else -> Tier.sd
        }
    }

    internal fun audioPoints(s: ParsedStream): ScoreReason = when (s.audio.codec) {
        AudioCodec.atmos -> ScoreReason("Atmos", 3.0)
        AudioCodec.trueHD -> ScoreReason("TrueHD", 2.0)
        AudioCodec.dtsHDMA -> ScoreReason("DTS-HD MA", 2.0)
        AudioCodec.ddPlus -> ScoreReason("DD+", 1.0)
        else -> ScoreReason("audio", 0.0)
    }

    internal fun playabilityPenalty(s: ParsedStream): Double {
        var penalty = 0.0
        val c = s.audio.codec
        if (c == AudioCodec.dts || c == AudioCodec.dtsHDMA) penalty -= 6
        if (c == AudioCodec.trueHD) penalty -= 4
        if (s.container == Container.mkv && (c == AudioCodec.dts || c == AudioCodec.trueHD)) penalty -= 3
        if (s.container == Container.avi || s.container == Container.wmv) penalty -= 8
        if (s.codec == Codec.av1) penalty -= 2
        return penalty
    }

    internal fun trustedAddonPoints(s: ParsedStream): ScoreReason = when {
        strongAddon.test(s.addonName) -> ScoreReason("strong-addon", 8.0)
        trustedAddon.test(s.addonName) -> ScoreReason("trusted-addon", 4.0)
        else -> ScoreReason("addon-neutral", 0.0)
    }

    internal fun addonPriorityPoints(s: ParsedStream): ScoreReason {
        val p = s.addonPriority ?: return ScoreReason("addon-priority-none", 0.0)
        return ScoreReason("addon-priority-${JS.string(p)}", max(0.0, 12 - p * 4))
    }

    internal fun expectedMinSizeBytes(resolution: Resolution, runtimeMin: Double): Double? {
        if (runtimeMin <= 0) return null
        val rate = when (resolution) {
            Resolution.k4 -> 60
            Resolution.p1080 -> 18
            Resolution.p720 -> 8
            Resolution.p480 -> 3
            Resolution.sd -> 2
        }
        return rate * runtimeMin * 1024 * 1024
    }

    internal fun bitrateBudgetPenalty(s: ParsedStream, opts: ScoreOptions, cached: Boolean): ScoreReason {
        val fine = ScoreReason("bitrate-ok", 0.0)
        val budget = opts.bandwidthMbps?.takeIf { it > 0 } ?: return fine
        val size = known(s.size)
        val runtime = opts.runtimeMinutes?.takeIf { it > 0 }
        if (size != null && runtime != null) {
            val required = (size * 8) / (runtime * 60) / 1_000_000
            if (required > budget * 1.1) {
                val severity = if (required > budget * 1.5) -120.0 else -45.0
                return ScoreReason(
                    "bitrate-exceeds-budget:${JS.toFixed(required, 0)}>${JS.toFixed(budget, 0)}Mbps", if (cached) severity + 10 else severity,
                )
            }
            if (required > budget * 0.8) return ScoreReason("bitrate-tight:${JS.toFixed(required, 0)}/${JS.toFixed(budget, 0)}Mbps", -12.0)
        }
        if (s.resolution == Resolution.k4 && budget < 25) return ScoreReason("low-bandwidth-4k", if (cached) -30.0 else -60.0)
        if (s.resolution == Resolution.p1080 && budget < 8) return ScoreReason("low-bandwidth-1080p", if (cached) -20.0 else -45.0)
        return fine
    }

    internal fun camInFilenamePenalty(s: ParsedStream): Double {
        if (s.source.isTheaterCapture || (s.resolution != Resolution.p1080 && s.resolution != Resolution.k4)) return 0.0
        val said = listOfNotNull(s.name, s.title, s.behaviorHints?.filename, s.behaviorHints?.fileName, s.description).joinToString(" \n ")
        if (!camMarker.test(Hay(said))) return 0.0
        return if (s.resolution == Resolution.k4) -200.0 else -100.0
    }

    internal fun sizeMislabelPenalty(s: ParsedStream, expectedMin: Double?): Double {
        val size = s.size?.takeIf { it > 0 } ?: return 0.0
        val least = known(expectedMin) ?: return 0.0
        if (s.source.isTheaterCapture || s.releaseGroupNormalized in lossyGroups || size >= least) return 0.0
        val ratio = size / least
        return if (ratio < 0.25) -120.0 else if (ratio < 0.5) -60.0 else if (ratio < 0.75) -20.0 else 0.0
    }

    private fun impossiblySmallMoviePenalty(s: ParsedStream, opts: ScoreOptions, release: Release): ScoreReason {
        if (opts.mediaKind == MediaKind.series) return ScoreReason("tiny-skip-series", 0.0)
        val size = known(s.size) ?: return ScoreReason("tiny-skip-no-size", 0.0)
        if (!release.stated) return ScoreReason("tiny-skip-no-date", 0.0)
        val days = release.days ?: return ScoreReason("tiny-skip-bad-date", 0.0)
        if (days >= 90) return ScoreReason("tiny-skip-mature", 0.0)
        if (s.source.isTheaterCapture) return ScoreReason("tiny-skip-theater", 0.0)
        val sizeMB = size / (1024 * 1024)
        if (sizeMB < 250) return ScoreReason("new-release-virus-${JS.string(JS.round(sizeMB))}mb", -250.0)
        if (sizeMB < max(500.0, (known(opts.runtimeMinutes) ?: 0.0) * 5)) return ScoreReason("new-release-no-label-${JS.string(JS.round(sizeMB))}mb", -200.0)
        return ScoreReason("tiny-ok", 0.0)
    }

    private fun undersizedNewReleasePenalty(s: ParsedStream, opts: ScoreOptions, release: Release): ScoreReason {
        if (opts.mediaKind == MediaKind.series) return ScoreReason("undersized-skip-series", 0.0)
        val size = known(s.size)
        if (!release.stated || size == null) return ScoreReason("undersized-skip-no-data", 0.0)
        val days = release.days ?: return ScoreReason("undersized-skip-bad-date", 0.0)
        if (days >= 90) return ScoreReason("undersized-skip-mature", 0.0)
        if (s.source.isTheaterCapture) return ScoreReason("undersized-skip-theater", 0.0)
        val sizeGB = size / gib
        return when {
            s.resolution == Resolution.k4 && sizeGB < 6 -> ScoreReason("4k-undersized-${JS.toFixed(sizeGB, 1)}gb", -250.0)
            s.resolution == Resolution.p1080 && sizeGB < 1.5 -> ScoreReason("1080p-undersized-${JS.toFixed(sizeGB, 1)}gb", -200.0)
            s.resolution == Resolution.p720 && sizeGB < 0.6 -> ScoreReason("720p-undersized-${JS.toFixed(sizeGB, 1)}gb", -80.0)
            else -> ScoreReason("undersized-ok", 0.0)
        }
    }

    private fun freshTheatricalAdjust(s: ParsedStream, opts: ScoreOptions, hasValidSize: Boolean, corpus: CorpusStats?, release: Release): ScoreReason {
        if (opts.mediaKind == MediaKind.series) return ScoreReason("fresh-skip-series", 0.0)
        if (!release.stated) return ScoreReason("fresh-skip-no-date", 0.0)
        val days = release.days ?: return ScoreReason("fresh-skip-bad-date", 0.0)
        val theaterDominated = corpus != null && corpus.trustedTrackedCount >= 4 && corpus.theaterCaptureFraction >= 0.4 &&
            corpus.theaterCaptureFraction > corpus.webishFraction
        if (days >= 150 || (!theaterDominated && days >= 30)) return ScoreReason("fresh-skip-mature", 0.0)

        if (s.source.isTheaterCapture) {
            if (theaterDominated) {
                val offset = if (s.source == Source.cam) 95.0 else if (s.source == Source.ts || s.source == Source.hdts) 75.0 else 65.0
                return ScoreReason("fresh-theater-cinema-window", offset)
            }
            return if (days < 14) ScoreReason("fresh-theater-mild-boost", 25.0) else ScoreReason("fresh-theater-neutral", 0.0)
        }
        val isRemuxOrBluray = s.source == Source.bluRay || s.remux
        val claimsHighQuality = s.source == Source.webDL || s.source == Source.webRip || isRemuxOrBluray || s.resolution == Resolution.p1080 ||
            s.resolution == Resolution.k4
        return when {
            !claimsHighQuality -> ScoreReason("fresh-low-quality-noise", 0.0)
            theaterDominated && isRemuxOrBluray -> ScoreReason("fresh-fake-remux", -200.0)
            theaterDominated && days < 0 -> ScoreReason("fresh-fake-prerelease", -160.0)
            theaterDominated && days < 14 -> ScoreReason("fresh-fake-prebluray", -90.0)
            theaterDominated -> ScoreReason("fresh-fake-soft", -45.0)
            isRemuxOrBluray && days < 14 -> ScoreReason("fresh-prebluray-suspect", -55.0)
            days < 0 && !hasValidSize -> ScoreReason("fresh-prerelease-soft", -35.0)
            else -> ScoreReason("fresh-soft-flag", -10.0)
        }
    }

    // Scoring

    fun score(s: ParsedStream, opts: ScoreOptions, corpus: CorpusStats? = null, clock: StreamClock): ScoredStream =
        score(s, opts, corpus, Release(opts.releaseDate, clock))

    /** Every one of them held against the whole list. */
    internal fun scoreAll(streams: List<ParsedStream>, opts: ScoreOptions, clock: StreamClock): List<ScoredStream> {
        val corpus = corpusStats(streams, opts, clock)
        val release = Release(opts.releaseDate, clock)
        return streams.map { score(it, opts, corpus, release) }
    }

    private fun score(s: ParsedStream, opts: ScoreOptions, corpus: CorpusStats?, release: Release): ScoredStream {
        val reasons = ArrayList<ScoreReason>(12)
        var score = 0.0
        fun add(signal: String, delta: Double) {
            score += delta
            reasons += ScoreReason(signal, delta)
        }
        fun add(reason: ScoreReason) {
            if (reason.delta != 0.0) add(reason.signal, reason.delta)
        }

        val cached = opts.activeDebrids.any { s.cached[it] == true }
        val hasURL = !s.url.isNullOrEmpty()
        val hasHash = !s.infoHash.isNullOrEmpty()
        when {
            cached -> add("cached", 60.0)
            easynews.test(s.addonName) || easynews.test(s.parsedTitle) -> add("easynews-direct", 60.0)
            hasURL -> add("direct url", 25.0)
        }

        add(resolutionPoints(s))
        s.hdrFormat?.let { add(it.text, if (it == HDRFormat.dvHDR10 || it == HDRFormat.dv) 6.0 else 5.0) }
        if (s.codec == Codec.hevc || s.codec == Codec.av1) add(s.codec.text, 1.0)
        add(audioPoints(s))
        if (s.audio.channels >= 6) add("${s.audio.channels}.0 channels", 2.0)

        if (!cached && s.seeders != null) {
            val seedDelta = min(floor(s.seeders / 10), 10.0)
            if (seedDelta > 0) {
                add("seeders=${JS.string(s.seeders)}", seedDelta)
            } else if (!hasURL && hasHash && s.seeders == 0.0) {
                add("zero-seeders-stale-meta", -20.0)
            }
            if (hasHash && s.seeders == 0.0) add("zero-seeders-soft", -8.0)
        }

        if (s.year != null && release.year != null) {
            val diff = abs(s.year - release.year)
            if (diff != 0.0) {
                val isRecent = release.days.let { it != null && abs(it) < 365 }
                val tail = "${s.year}vs${JS.string(release.year)}${if (isRecent) "-recent" else ""}"
                if (diff == 1.0) add("year-off-by-1:$tail", if (isRecent) -75.0 else -18.0) else add("year-mismatch:$tail", if (isRecent) -150.0 else -70.0)
            }
        }

        if (StreamParser.isTrustedGroup(s.releaseGroupNormalized)) add("group:${s.releaseGroupNormalized}", 2.0)
        if (!s.releaseGroupNormalized.isNullOrEmpty() && s.releaseGroupNormalized == opts.preferredReleaseGroup) {
            add("prev-episode-group:${s.releaseGroupNormalized}", 8.0)
        }
        if (s.remux) add("REMUX", 3.0)
        when (s.source) {
            Source.cam -> add("CAM penalty", -80.0)
            Source.ts, Source.hdts -> add("Telesync penalty", -60.0)
            Source.tc -> add("Telecine penalty", -50.0)
            Source.scr -> add("Screener penalty", -40.0)
            else -> Unit
        }
        if (s.proper || s.repackIteration > 0) {
            add(if (s.proper) "PROPER" else "REPACK${JS.string(s.repackIteration)}", min(2.0, if (s.repackIteration != 0.0) s.repackIteration else 1.0))
        }

        val multi = "Multi" in s.audioLanguages
        val single = opts.preferSingleAudioTrack == true
        if (!opts.preferredLanguages.isNullOrEmpty()) {
            val wanted = opts.preferredLanguages.map(JS::lowercased)
            when {
                s.audioLanguages.isEmpty() -> add("language-unknown", -3.0)
                s.audioLanguages.any { l -> JS.lowercased(l).let { ll -> wanted.any(ll::startsWith) } } -> add("preferred-language", 12.0)
                multi && single -> add("html5-multi-audio-penalty", -18.0)
                multi -> add("multi-language", 4.0)
                else -> add("language-mismatch", -14.0)
            }
        } else if (single && multi) {
            add("html5-multi-audio-penalty", -12.0)
        }

        if (s.scamScore > 0) add("scam-penalty", -s.scamScore.toDouble())
        if (hasURL && !cached) add("prelinked-url", 4.0)
        if (!opts.preferAddonId.isNullOrEmpty() && s.addonId == opts.preferAddonId) add("origin-addon", 250.0)
        add(trustedAddonPoints(s))
        add(addonPriorityPoints(s))
        add(ScoreReason("webview2-unfriendly", playabilityPenalty(s)))
        add(bitrateBudgetPenalty(s, opts, cached))

        val expectedMin = known(opts.runtimeMinutes)?.let { expectedMinSizeBytes(s.resolution, it) }
        add(ScoreReason("size-mismatch", sizeMislabelPenalty(s, expectedMin)))
        add(ScoreReason("title-says-hires-filename-says-cam", camInFilenamePenalty(s)))
        add(undersizedNewReleasePenalty(s, opts, release))
        add(impossiblySmallMoviePenalty(s, opts, release))
        val hasValidSize = expectedMin != null && s.size != null && s.size >= expectedMin
        add(freshTheatricalAdjust(s, opts, hasValidSize, corpus, release))
        return ScoredStream(s, score, reasons, tier(s))
    }

    // Ranking

    fun rankAndPick(
        scored: List<ScoredStream>, activeDebrids: List<DebridSlug>, preferAAC: Boolean = false, respectAddonOrder: Boolean = false,
    ): RankedPicker {
        val byScore = compareByDescending<ScoredStream> { it.score }
        val all = scored.sortedWith(
            if (respectAddonOrder) compareBy<ScoredStream>({ it.stream.addonPriority ?: MAX_SAFE }, { it.stream.addonReturnIdx ?: MAX_SAFE }).then(byScore) else byScore,
        )
        val cached = all.filter { StreamCached.isCached(it.parsed, activeDebrids) }
        val byTier = mutableMapOf<Tier, ScoredStream>()
        for (s in cached + all) if (s.tier !in byTier) byTier[s.tier] = s
        val aac = if (preferAAC) cached.firstOrNull { it.parsed.audio.codec == AudioCodec.aac } else null
        return RankedPicker(aac ?: cached.firstOrNull(), byTier, all)
    }
}
