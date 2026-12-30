package app.harbor.core.streams

import kotlinx.serialization.json.JsonObject

/** What a source's text says about whether a debrid service holds it, and which transport it is. */
object StreamCached {
    // ⚡ 26A1 and ✅ 2705 mean held; ⬇ 2B07, ⏳ 23F3, ⌛ 231B, ⏬ 23EC, 🔽 1F53D and ☁ 2601 mean waiting.
    private val uncachedMarker =
        Rx("""\b(?:rd|ad|pm|dl|tb|oc)\s*download\b|\buncached\b|[\u2B07\u23F3\u231B\u23EC\u{1F53D}\u2601]""", "iu")
    private val cachedMarker = Rx("""[\u26A1\u2705]""", "u")
    private val debridTag = Rx(
        """\[(?:realdebrid|real-debrid|torbox|alldebrid|all-debrid|premiumize|debridlink|debrid-link|easydebrid|offcloud|rd|ad|pm|dl|tb|trb|oc|ed|putio)(?:\+|\u26A1|\u2705|\u2B07|\u23F3|\]|\s)""",
        "iu",
    )

    private fun text(s: AddonStream): String = "${s.name ?: ""} ${s.title ?: ""} ${s.description ?: ""}"

    fun hasUncachedMarker(s: AddonStream): Boolean = uncachedMarker.test(text(s))
    fun hasCachedMarker(s: AddonStream): Boolean = cachedMarker.test(text(s))
    fun hasDebridMarker(s: AddonStream): Boolean = text(s).let { debridTag.test(it) || uncachedMarker.test(it) || cachedMarker.test(it) }

    /** Whether it plays at once: a link that is not marked as waiting, or held by an active debrid service. */
    fun isCached(s: ParsedStream, active: List<DebridSlug>): Boolean =
        active.any { s.cached[it] == true } || (s.url != null && !hasUncachedMarker(s.stream))

    /** A torrent with no sign of a debrid service behind it. */
    fun isP2p(s: AddonStream, cached: Map<DebridSlug, Boolean>?): Boolean {
        if (s.infoHash.isNullOrEmpty() || cached?.containsValue(true) == true) return false
        return text(s).let { !debridTag.test(it) && !cachedMarker.test(it) }
    }
}

enum class StreamMode { both, addons, p2p }

/** Anything a transport preference can be applied to: a stream as an addon sent it, or as it was parsed. */
interface StreamModeCandidate {
    val addonStream: AddonStream
    val cachedFlags: Map<DebridSlug, Boolean>?
}

object StreamModes {
    private val videoFileExtension = Rx("""\.(?:mkv|mp4|avi|mov|m4v|webm|ts|m3u8|mpd|flv|wmv|m2ts|mpg|mpeg|ogv|3gp)(?:[?#]|$)""", "i")
    private val httpURL = Rx("""^(?:https?:)?\/\/""", "i")

    fun hasVideoFileExtension(value: String?): Boolean = videoFileExtension.test(JS.trim(value ?: ""))

    private fun hasProxyHeaders(v: JsonObject?): Boolean =
        !v?.get("request").obj.isNullOrEmpty() || !v?.get("response").obj.isNullOrEmpty()

    /**
     * Whether a result that is not a torrent carries enough to be played inside the app. A plain web link
     * proves nothing: addons sometimes put a watch page where a media file belongs.
     */
    fun hasDirectMediaEvidence(c: StreamModeCandidate): Boolean {
        val stream = c.addonStream
        val hints = stream.behaviorHints
        val url = JS.trim(stream.url ?: "")
        if (hasVideoFileExtension(url) || hasVideoFileExtension(stream.hintedFilename)) return true
        if ((hints?.videoSize ?: 0.0) > 0) return true
        if (hints?.notWebReady == true || hasProxyHeaders(hints?.proxyHeaders) || !hints?.headers.isNullOrEmpty()) return true
        if (url.isNotEmpty() && url != "#" && !httpURL.test(url)) return true
        return !stream.infoHash.isNullOrEmpty() && !StreamCached.isP2p(stream, c.cachedFlags)
    }

    /**
     * Applies the transport preference without letting external results hide valid torrents. When the
     * preferred transport has nothing, everything stays visible so the picker is never empty for it.
     */
    fun <T : StreamModeCandidate> filter(streams: List<T>, mode: String?): List<T> {
        if (mode != "p2p" && mode != "addons") return streams
        val (p2p, others) = streams.partition { StreamCached.isP2p(it.addonStream, it.cachedFlags) }
        if (mode == "p2p") return p2p.ifEmpty { streams }
        return if (others.any(::hasDirectMediaEvidence)) others else streams
    }
}
