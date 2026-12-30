package app.harbor.core.picker

import app.harbor.core.debrid.TorrentSource
import app.harbor.core.streams.AddonStream
import app.harbor.core.streams.ParsedStream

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
