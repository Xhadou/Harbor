package app.harbor.core.debrid

import app.harbor.core.streams.AddonStream
import app.harbor.core.streams.DebridHoldings
import app.harbor.core.streams.DebridSlug
import app.harbor.core.streams.ParsedStream
import app.harbor.core.streams.StreamCached

/** What the profile's services add to a list of sources. */
data class SourceServices(
    val slugs: List<DebridSlug> = emptyList(),
    val holdings: List<DebridHoldings> = emptyList(),
    /** Their own torrents that hold the title. */
    val library: List<AddonStream> = emptyList(),
)

/** A torrent as addons name one (magnet.ts, stremio-stream.ts). */
data class TorrentSource(val infoHash: String, val fileIdx: Int? = null, val trackers: List<String> = emptyList()) {
    val magnet: String get() = "magnet:?xt=urn:btih:$infoHash"

    /** A private tracker's address holds its user's key. */
    override fun toString() = "TorrentSource($infoHash)"

    data class File(val index: Int, val path: String, val length: Long)

    companion object {
        private val hex = Regex("[0-9a-fA-F]{40}")
        private val video = Regex("\\.(mkv|mp4|m4v|avi|mov|webm|ts|wmv|flv|mpg|mpeg|m2ts)$", RegexOption.IGNORE_CASE)
        private val kinds = listOf("udp://", "http://", "https://", "ws://", "wss://")

        /** Null when the source is no torrent. A link beside the hash plays by the link. */
        fun of(s: AddonStream): TorrentSource? {
            val hash = s.infoHash?.trim()?.takeIf(hex::matches) ?: return null
            if (!s.url.isNullOrEmpty()) return null
            return TorrentSource(hash.lowercase(), s.fileIdx?.let { d -> d.toInt().takeIf { it >= 0 && it.toDouble() == d } }, trackers(s.sources))
        }

        internal fun trackers(sources: List<String>?): List<String> = sources.orEmpty().mapNotNull { s ->
            if (s.startsWith("tracker:")) s.drop(8) else s.takeIf { kinds.any(s::startsWith) }
        }

        /** The videos in it, the largest first. */
        fun videos(files: List<File>): List<File> = files.filter { video.containsMatchIn(it.path) }.sortedByDescending { it.length }
    }
}

/** Whether torrents may come from other viewers' computers. A phone plays them through a debrid service alone. */
data class TorrentRules(val enabled: Boolean = false) {
    /** One seeder or none never gets a film started. */
    fun allows(s: ParsedStream): Boolean = enabled && TorrentSource.of(s.stream) != null && (s.seeders ?: 2.0) >= 2
}

/**
 * Where a torrent comes from: the viewer's services, or other viewers' computers (streams/resolve.ts,
 * use-pick-handler.ts).
 */
sealed interface SourceRoute {
    data object Peers : SourceRoute

    /** The addon says no service has it, so peers are quicker; the services after them. */
    data object PeersFirst : SourceRoute
    data class Services(val orPeers: Boolean) : SourceRoute

    companion object {
        fun of(s: ParsedStream, by: List<DebridSlug>, torrents: TorrentRules): SourceRoute {
            if (by.isEmpty()) return Peers
            val peers = !isHeld(s, by) && torrents.allows(s)
            return if (peers && StreamCached.hasUncachedMarker(s.stream)) PeersFirst else Services(orPeers = peers)
        }

        /** A download takes its time anyway: what no service holds comes from peers where they are allowed. */
        fun ofDownload(s: ParsedStream, held: Boolean, by: List<DebridSlug>, torrents: TorrentRules): SourceRoute {
            if (by.isEmpty()) return Peers
            return if (!held && torrents.allows(s) && StreamCached.isP2p(s.stream, null)) Peers else Services(orPeers = false)
        }

        /** One of the services has it. */
        fun isHeld(s: ParsedStream, by: List<DebridSlug>): Boolean = by.any { s.cached[it] == true || s.inLibrary[it] == true }

        /** It may start by itself: a link, what a service holds, and from peers only where the profile said so. */
        fun startsItself(s: ParsedStream, by: List<DebridSlug>, torrents: TorrentRules, consent: Boolean): Boolean =
            TorrentSource.of(s.stream) == null || isHeld(s, by) || (consent && torrents.allows(s))

        /** Picked by hand it would come from peers, which is asked about first. */
        fun asks(s: ParsedStream, by: List<DebridSlug>, torrents: TorrentRules, consent: Boolean): Boolean =
            TorrentSource.of(s.stream) != null && !consent && of(s, by, torrents) !is Services
    }
}

/** What "Copy link" takes along: the link, or a magnet link for a torrent (copy-link-button.tsx). */
val AddonStream.link: String?
    get() {
        listOf(url, externalUrl).firstOrNull { !it.isNullOrEmpty() }?.let { return it }
        val t = TorrentSource.of(this) ?: return null
        val name = behaviorHints?.filename?.ifEmpty { null }?.let { "dn" to it }
        return "magnet:?" + (listOf("xt" to "urn:btih:${t.infoHash}") + listOfNotNull(name) + t.trackers.map { "tr" to it }).joinToString("&") { (k, v) -> "$k=${v.queryEncoded}" }
    }

/** The address to show in a browser. */
val AddonStream.webAddress: String?
    get() = listOf(url, externalUrl).firstOrNull { !it.isNullOrEmpty() }?.takeIf { a -> listOf("http://", "https://").any { a.startsWith(it, ignoreCase = true) } }
