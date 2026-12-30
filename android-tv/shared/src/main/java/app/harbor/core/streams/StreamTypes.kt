package app.harbor.core.streams

import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject

// `text` is the word the Mac's app and the saved settings use for each.

enum class Resolution(val text: String) { k4("4K"), p1080("1080p"), p720("720p"), p480("480p"), sd("SD") }

enum class HDRFormat(val text: String) { hdr10("HDR10"), hdr10Plus("HDR10+"), dv("DV"), dvHDR10("DV+HDR10"), hlg("HLG") }

enum class Codec(val text: String) { hevc("HEVC"), avc("AVC"), av1("AV1"), vp9("VP9"), mpeg2("MPEG2"), other("Other") }

enum class AudioCodec(val text: String) {
    atmos("Atmos"), trueHD("TrueHD"), dtsHDMA("DTS-HD MA"), dts("DTS"), ddPlus("DD+"),
    ac3("AC3"), aac("AAC"), opus("Opus"), flac("FLAC"), other("Other"),
}

enum class Source(val text: String) {
    bluRay("BluRay"), remux("REMUX"), webDL("WEB-DL"), webRip("WEBRip"), bdRip("BDRip"),
    hdRip("HDRip"), dvdRip("DVDRip"), hdtv("HDTV"), cam("CAM"), ts("TS"), hdts("HDTS"),
    tc("TC"), scr("SCR"), other("Other");

    /** A recording made in a cinema, which no later release of the film should be mistaken for. */
    val isTheaterCapture: Boolean get() = this == cam || this == ts || this == hdts || this == tc
}

enum class Container { mkv, mp4, m4v, avi, webm, mov, ts, wmv }

enum class Tier(val text: String) {
    k4DV("4K_DV"), k4HDR("4K_HDR"), k4("4K"), p1080HDR("1080p_HDR"), p1080("1080p"),
    p720("720p"), sd("SD"), rough("ROUGH"),
}

/** `bitDepth` is what the text says of bits, which is the picture's as often as the sound's. */
data class AudioInfo(val codec: AudioCodec, val channels: Int, val bitDepth: Int? = null)

/** What an addon sent for one source. Fields keep the meaning they have in the Stremio protocol. */
data class AddonStream(
    val addonId: String,
    val addonName: String,
    val name: String? = null,
    val title: String? = null,
    val description: String? = null,
    val infoHash: String? = null,
    val fileIdx: Double? = null,
    val fileMustInclude: String? = null,
    val url: String? = null,
    val ytId: String? = null,
    val externalUrl: String? = null,
    val nzbUrl: String? = null,
    val behaviorHints: BehaviorHints? = null,
    val sources: List<String>? = null,
    val availability: Double? = null,
    val addonUrl: String? = null,
    val addonPriority: Double? = null,
    val addonReturnIdx: Double? = null,
    val contributors: List<Contributor>? = null,
) : StreamModeCandidate {
    override val addonStream: AddonStream get() = this
    override val cachedFlags: Map<DebridSlug, Boolean>? get() = null

    /** Its links, its trackers and its addon's address may hold keys: none of them in a log. */
    override fun toString() = "AddonStream($addonId, $name)"

    data class BehaviorHints(
        val bingeGroup: String? = null,
        val videoHash: String? = null,
        val videoSize: Double? = null,
        val filename: String? = null,
        val fileName: String? = null,
        val notWebReady: Boolean? = null,
        /** Kept as received: the order of the keys is part of how two playback links are told apart. */
        val proxyHeaders: JsonObject? = null,
        val headers: JsonObject? = null,
    )

    data class Contributor(val id: String, val name: String)

    /** The hint a file name may be under, in the order the app reads them. */
    val hintedFilename: String? get() = behaviorHints?.filename ?: behaviorHints?.fileName

    companion object {
        /** What an addon says of a stream is read with expressions whose time grows with the square of its length: no real one comes near this. */
        internal const val LONGEST = 4_000
        private val JsonElement?.words: String?
            get() = string?.let { s -> if (s.length <= LONGEST) s else s.substring(0, if (s[LONGEST - 1].isHighSurrogate()) LONGEST - 1 else LONGEST) }

        /** Reads a stream as an addon writes it. A field of the wrong type is as good as absent. */
        fun of(json: JsonElement): AddonStream = AddonStream(
            addonId = json.at("addonId").string ?: "",
            addonName = json.at("addonName").string ?: "",
            name = json.at("name").words,
            title = json.at("title").words,
            description = json.at("description").words,
            infoHash = json.at("infoHash").string,
            fileIdx = json.at("fileIdx").double,
            fileMustInclude = json.at("fileMustInclude").string,
            url = json.at("url").string,
            ytId = json.at("ytId").string,
            externalUrl = json.at("externalUrl").string,
            nzbUrl = json.at("nzbUrl").string,
            behaviorHints = json.at("behaviorHints").obj?.let { h ->
                BehaviorHints(
                    bingeGroup = h["bingeGroup"].string,
                    videoHash = h["videoHash"].string,
                    videoSize = h["videoSize"].double,
                    filename = h["filename"].words,
                    fileName = h["fileName"].words,
                    notWebReady = h["notWebReady"].bool,
                    proxyHeaders = h["proxyHeaders"].obj,
                    headers = h["headers"].obj,
                )
            },
            sources = json.at("sources").array?.mapNotNull { it.string },
            availability = json.at("availability").double,
            addonUrl = json.at("addonUrl").string,
            addonPriority = json.at("addonPriority").double,
            addonReturnIdx = json.at("addonReturnIdx").double,
            contributors = json.at("contributors").array?.mapNotNull { c ->
                Contributor(c.at("id").string ?: return@mapNotNull null, c.at("name").string ?: return@mapNotNull null)
            },
        )
    }
}

/** A source with what the app read out of its text. */
data class ParsedStream(
    val stream: AddonStream,
    /** Where this stream stood in what the pipeline was given. It tells apart two streams that read alike. */
    val ordinal: Int = 0,
    val parsedTitle: String,
    val episodeTitle: String? = null,
    val resolution: Resolution,
    val hdrFormat: HDRFormat? = null,
    val codec: Codec,
    val source: Source,
    val audio: AudioInfo,
    val audioLanguages: List<String> = emptyList(),
    override val size: Double? = null,
    override val seeders: Double? = null,
    val cached: Map<DebridSlug, Boolean> = emptyMap(),
    val cacheVerified: Map<DebridSlug, Boolean> = emptyMap(),
    val inLibrary: Map<DebridSlug, Boolean> = emptyMap(),
    val container: Container? = null,
    val releaseGroup: String? = null,
    val releaseGroupNormalized: String? = null,
    val remux: Boolean = false,
    val edition: String? = null,
    val year: Int? = null,
    val yearRange: List<Int>? = null,
    val season: Int? = null,
    val episode: Int? = null,
    val episodeEnd: Int? = null,
    val seasonPack: Boolean = false,
    val discIndex: Double? = null,
    val repackIteration: Double = 0.0,
    val proper: Boolean = false,
    val hardcoded: Boolean = false,
    val animeHash: String? = null,
    val scamScore: Int = 0,
) : StreamModeCandidate, SourceSortable {
    override val addonStream: AddonStream get() = stream
    override val cachedFlags: Map<DebridSlug, Boolean> get() = cached

    val name: String? get() = stream.name
    val title: String? get() = stream.title
    val description: String? get() = stream.description
    val infoHash: String? get() = stream.infoHash
    val fileIdx: Double? get() = stream.fileIdx
    val url: String? get() = stream.url
    val ytId: String? get() = stream.ytId
    val externalUrl: String? get() = stream.externalUrl
    val nzbUrl: String? get() = stream.nzbUrl
    val behaviorHints: AddonStream.BehaviorHints? get() = stream.behaviorHints
    val addonId: String get() = stream.addonId
    val addonName: String get() = stream.addonName
    val addonUrl: String? get() = stream.addonUrl
    val addonPriority: Double? get() = stream.addonPriority
    val addonReturnIdx: Double? get() = stream.addonReturnIdx
    val contributors: List<AddonStream.Contributor>? get() = stream.contributors
    val hintedFilename: String? get() = stream.hintedFilename

    /** Whether any debrid service is known to hold it. */
    val isCachedAnywhere: Boolean get() = cached.values.any { it }
}

data class ScoreReason(val signal: String, val delta: Double)

data class ScoredStream(val parsed: ParsedStream, val score: Double, val reasons: List<ScoreReason>, val tier: Tier) :
    StreamModeCandidate, SourceSortable {
    val stream: AddonStream get() = parsed.stream
    override val addonStream: AddonStream get() = parsed.stream
    override val cachedFlags: Map<DebridSlug, Boolean> get() = parsed.cached
    override val size: Double? get() = parsed.size
    override val seeders: Double? get() = parsed.seeders
}

data class RankedPicker(val primary: ScoredStream?, val byTier: Map<Tier, ScoredStream>, val all: List<ScoredStream>)

data class Rejection(val stream: ParsedStream, val reason: String)
