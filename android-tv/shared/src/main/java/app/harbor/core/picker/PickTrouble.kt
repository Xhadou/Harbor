package app.harbor.core.picker

import app.harbor.core.streams.AddonStream

/** Why a picked source can't be opened, in plain words (streams/resolve.ts, picker-utils.ts translatePickerError). */
object PickTrouble {
    /**
     * What the source itself says, before anything is opened; null: it may be tried. `services`: the profile has a
     * key for one. `peers`: torrents may come from other viewers.
     */
    fun code(s: AddonStream, services: Boolean, peers: Boolean): String? = when {
        !s.url.isNullOrEmpty() -> if (s.url == "#") "addon-not-configured" else null
        s.opensPage -> "external-url-only"
        !s.ytId.isNullOrEmpty() -> null
        !s.nzbUrl.isNullOrEmpty() -> "nzb-needs-external-player"
        s.infoHash.isNullOrEmpty() -> "no-source"
        else -> if (services || peers) null else "direct-torrent-disabled"
    }

    /** A file for a download program: it can be listed, and never played. */
    fun isNzb(s: AddonStream): Boolean = !s.nzbUrl.isNullOrEmpty() && listOf(s.url, s.ytId, s.infoHash, s.externalUrl).all { it.isNullOrEmpty() }

    /** `debrid` has the words for what the viewer's services say (`DebridWords.key`). */
    fun key(code: String, debrid: (String) -> String): String = when (code) {
        "no-debrid-configured" -> "Add a debrid provider in Settings first."
        "direct-torrent-disabled" -> "Add a debrid provider in Settings first."
        "no-source" -> "This stream has no playable source."
        "addon-not-configured" -> "This addon isn't fully configured. Open its setup page and finish the wizard."
        "external-url-only" -> "This source only opens in an external browser, not in Harbor's player."
        "youtube-only" -> "This is a YouTube link, not a video file. Open it in a browser instead."
        "nzb-needs-external-player" -> "This is a raw NZB file. It needs SABnzbd or NZBGet to download first, then play."
        "debrid-source-not-ready" -> "This source isn't ready on your debrid yet. Try it again in a moment or pick another."
        else -> debrid(code)
    }
}
