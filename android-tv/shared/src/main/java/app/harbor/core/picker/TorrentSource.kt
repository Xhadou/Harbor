package app.harbor.core.picker

import app.harbor.core.streams.AddonStream
import app.harbor.core.streams.DebridHoldings
import app.harbor.core.streams.DebridSlug
import app.harbor.core.streams.ParsedStream
import java.util.Locale

/** A torrent as addons name one (magnet.ts, stremio-stream.ts). */
data class TorrentSource(val infoHash: String, val fileIdx: Int? = null) {
    companion object {
        /** Null when the source is no torrent. A link beside the hash plays by the link. */
        fun of(s: AddonStream): TorrentSource? {
            val hash = s.infoHash?.trim()?.takeIf { h -> h.length == 40 && h.all { it in '0'..'9' || it in 'a'..'f' || it in 'A'..'F' } } ?: return null
            if (!s.url.isNullOrEmpty()) return null
            return TorrentSource(hash.lowercase(Locale.ROOT), s.fileIdx?.toInt()?.takeIf { it >= 0 && it.toDouble() == s.fileIdx })
        }
    }
}

/** Whether torrents may come from other viewers' computers. A phone plays them through a debrid service alone, so it is off. */
data class TorrentRules(val enabled: Boolean = false) {
    /** One seeder or none never gets a film started. */
    fun allows(s: ParsedStream): Boolean = enabled && TorrentSource.of(s.stream) != null && (s.seeders ?: 2.0) >= 2
}

/** What the profile's services add to a list of sources. */
data class SourceServices(
    val slugs: List<DebridSlug> = emptyList(),
    val holdings: List<DebridHoldings> = emptyList(),
    /** Their own torrents that hold the title. */
    val library: List<AddonStream> = emptyList(),
)

/** Whether a service of the profile holds the torrent, so that it plays from there and not from peers. */
val ParsedStream.heldByDebrid: Boolean get() = TorrentSource.of(stream) != null && (cached.containsValue(true) || inLibrary.containsValue(true))

/** A torrent no service holds: it comes from other viewers' computers. */
val ParsedStream.playsFromPeers: Boolean get() = TorrentSource.of(stream) != null && !heldByDebrid

/** It is a link already, or somebody holds the torrent. */
val ParsedStream.isInstant: Boolean get() = url != null || SourceTable.isCachedAnywhere(this) || inLibrary.containsValue(true)

/**
 * What names this source from one time to the next: its link, or the torrent's file, whose address differs every
 * time. Null for what the app cannot open.
 */
val AddonStream.sourceKey: String?
    get() {
        if (!url.isNullOrEmpty()) return url.takeIf { u -> listOf("http://", "https://", "file://").any(u::startsWith) }
        TorrentSource.of(this)?.let { return "torrent:${it.infoHash}/${it.fileIdx ?: ""}" }
        return if (ytId.isNullOrEmpty()) null else "youtube:$ytId"
    }
