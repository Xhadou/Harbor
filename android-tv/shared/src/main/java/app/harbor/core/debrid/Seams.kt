package app.harbor.core.debrid

import app.harbor.core.streams.DebridSlug

// What the debrid code needs of the words and of the sources' code (HarborKit/Streams), kept to these few shapes so
// that the two can be put together in one place.

/** As in core/base/Words.kt: marks a key of the word tables for the scan of the code. */
internal fun trKey(key: String): String = key

/** Which episode is asked for (Streams/EpisodeFile.swift). */
data class EpisodeHint(val season: Int?, val episode: Int?)

/** A file of a torrent as a service lists it. */
class DebridFile(val name: String, val size: Double)

/** The file that was picked, or why none was: "no-video-file" or "episode-unconfirmed". */
sealed interface PickedFile {
    data class At(val index: Int) : PickedFile
    data class None(val code: String) : PickedFile
}

/**
 * `EpisodeFile.pick`: which of a torrent's files is the one asked for, with `DebridCall.isFilm`
 * telling what a video is.
 */
fun interface PickFile {
    fun pick(files: List<DebridFile>, fileIdx: Int?, episode: EpisodeHint?): PickedFile
}

/** What a release's name says (`PTT.parse`). */
data class NameRead(val title: String, val year: Int? = null, val season: Int? = null, val episode: Int? = null, val resolution: String? = null)

fun interface ReadName {
    fun read(name: String): NameRead
}

/** What is read of a source here: the fields of `ParsedStream` and of the `AddonStream` in it. */
interface DebridSource {
    val infoHash: String?
    val fileIdx: Double?
    val url: String?
    val externalUrl: String?
    /** `behaviorHints.filename` */
    val filename: String?
    val sources: List<String>?
    val size: Double?
    val seeders: Double?
    val cached: Map<DebridSlug, Boolean>
    val cacheVerified: Map<DebridSlug, Boolean>
    val inLibrary: Map<DebridSlug, Boolean>
    /** `StreamCached.hasUncachedMarker` */
    val hasUncachedMarker: Boolean
    /** `StreamCached.isP2p` with nothing known of the services. */
    val isP2p: Boolean
}

/** A torrent made into a source here, to be read as an `AddonStream`. */
data class FoundStream(
    val addonId: String,
    val addonName: String,
    val name: String? = null,
    val title: String? = null,
    val infoHash: String,
    val fileIdx: Int? = null,
    val sources: List<String>? = null,
    /** `behaviorHints.filename` */
    val filename: String? = null,
)

/** What a debrid service said about the sources: which it holds, and which are in the viewer's library. */
data class DebridHoldings(
    val slug: DebridSlug,
    /** Lowercase info hashes the service has cached. */
    val cachedHashes: Set<String> = emptySet(),
    /** Lowercase info hashes in the viewer's own library there. */
    val libraryHashes: Set<String> = emptySet(),
)
