package app.harbor.core.streams

/** The parts of an installed addon the stream rules look at. */
data class AddonDescriptor(
    val manifestId: String?,
    val manifestName: String?,
    /** Resource names: a resource written as a bare string is its own name. */
    val resourceNames: List<String>,
    val transportUrl: String,
)

enum class AddonFamily { aiostreams, aiostatus, mediafusion, torrentio, comet, other }

object AddonRanking {
    private val aiostatus = Rx("""aiostatus|aio[\s\-]?status|--status--|stremio[\s\-]?status""")
    private val aiostreams = Rx("""aiostreams|aio[\s\-]?streams""")

    fun family(a: AddonDescriptor): AddonFamily {
        val text = JS.lowercased("${a.manifestId ?: ""} ${a.manifestName ?: ""} ${a.transportUrl}")
        return when {
            aiostatus.test(text) -> AddonFamily.aiostatus
            aiostreams.test(text) -> AddonFamily.aiostreams
            "mediafusion" in text -> AddonFamily.mediafusion
            "comet" in text -> AddonFamily.comet
            "torrentio" in text -> AddonFamily.torrentio
            else -> AddonFamily.other
        }
    }

    fun isRanked(a: AddonDescriptor): Boolean = family(a) == AddonFamily.aiostreams
    fun isStatusOnly(a: AddonDescriptor): Boolean = family(a) == AddonFamily.aiostatus

    /** Stremio's own Local Files addon, which lives on the loopback of Stremio's app and cannot answer here. */
    fun isStremioLocal(a: AddonDescriptor): Boolean =
        JS.lowercased(a.manifestId ?: "") == "org.stremio.local" || "/local-addon/" in JS.lowercased(a.transportUrl)

    /** TorBox took its hosted addon down; its playback and cache checks go through its API instead. */
    fun isRetiredTorbox(a: AddonDescriptor): Boolean =
        JS.lowercased(a.manifestId ?: "") == "app.torbox.stremio" || "stremio.torbox.app" in JS.lowercased(a.transportUrl)

    /** They answer with status cards, live in Stremio's own app, or were taken down. */
    fun isSilent(a: AddonDescriptor): Boolean = isStatusOnly(a) || isStremioLocal(a) || isRetiredTorbox(a)

    private val slow = Rx("mediafusion|comet|torrentio|knightcrawler|aiostreams|jackettio|torbox", "i")

    /** How long the addon may take, in seconds: the setting, or more for those that ask many others. */
    internal fun wait(a: AddonDescriptor, setting: Double): Double = when {
        // The setting starts at 8.
        setting < 8 -> setting
        family(a) == AddonFamily.aiostreams -> maxOf(60.0, setting)
        listOf(a.manifestName, a.manifestId, a.transportUrl).any { slow.test(it ?: "") } -> maxOf(22.0, setting)
        else -> setting
    }

    fun declaresStream(a: AddonDescriptor): Boolean = "stream" in a.resourceNames

    fun key(a: AddonDescriptor): String = JS.lowercased(JS.trim(a.manifestId ?: "")).ifEmpty { "host:${hostOf(a.transportUrl)}" }

    /** Where each addon stands in the viewer's chosen order; those not in it follow, in their own order. */
    class Ranker internal constructor(private val position: Map<String, Int>, private val base: Int) {
        fun rank(index: Int, addon: AddonDescriptor): Int = position[key(addon)] ?: (base + index)
    }

    fun resolveRanks(addons: List<AddonDescriptor>, prefs: List<String>): Ranker? {
        if (prefs.isEmpty() || addons.count(::declaresStream) < 2) return null
        return Ranker(prefs.withIndex().associate { (i, k) -> k to i }, prefs.size)
    }

    // Hosts

    private val specialPorts = mapOf("http" to 80, "https" to 443, "ws" to 80, "wss" to 443, "ftp" to 21, "file" to null)
    private val schemeRx = Rx("""^([a-z][a-z0-9+.-]*):""", "i")
    private const val forbidden = " #%/:<>?@[\\]^|"

    /**
     * `new URL(url).host`, or the text itself when it is not a URL. Hosts are not converted from Unicode to
     * their ASCII form.
     */
    fun hostOf(url: String): String {
        val text = JS.trimURL(url).filter { it != '\t' && it != '\n' && it != '\r' }
        val scheme = JS.lowercased(schemeRx.firstMatch(text)?.get(1) ?: return url)
        val special = scheme in specialPorts
        var rest = text.substring(scheme.length + 1)
        if (special) rest = rest.replace('\\', '/')
        rest = when {
            // `http:example.com` is read as `http://example.com`, after any run of slashes.
            special && scheme != "file" -> rest.trimStart('/')
            rest.startsWith("//") -> rest.substring(2)
            else -> return ""
        }
        val authority = rest.takeWhile { it != '/' && it != '?' && it != '#' }.substringAfterLast('@')
        var host = authority
        var port = ""
        val colon = authority.lastIndexOf(':')
        if (colon >= 0 && !(authority.startsWith("[") && authority.lastIndexOf(']').let { it < 0 || it > colon })) {
            host = authority.substring(0, colon)
            port = authority.substring(colon + 1)
        }
        if (special && scheme != "file" && host.isEmpty()) return url
        if (port.isNotEmpty()) {
            val n = if (port.all { it in '0'..'9' }) port.toIntOrNull() else null
            if (n == null || n > 65535) return url
            port = if (n == specialPorts[scheme]) "" else n.toString()
        }
        if (special) {
            host = JS.lowercased(host)
            val bracketed = host.startsWith("[") && host.endsWith("]")
            if (!bracketed && host.any { it in forbidden || it < ' ' || it == '\u007F' }) return url
        }
        return if (port.isEmpty()) host else "$host:$port"
    }
}

/** Moves what the viewer ranked ahead of what scored well, when they asked for that. */
object StreamPriority {
    private fun pri(s: ScoredStream): Double = s.stream.addonPriority ?: MAX_SAFE

    /** Streams are told apart by `ordinal`, so those given must have distinct ones. */
    fun apply(picker: RankedPicker, active: Boolean, activeDebrids: List<DebridSlug>): RankedPicker {
        if (!active) return picker
        val all = picker.all.sortedBy(::pri)
        if (all.indices.all { all[it].parsed.ordinal == picker.all[it].parsed.ordinal }) return picker
        return RankedPicker(promote(picker.primary, all, activeDebrids), bestOfEachTier(all, activeDebrids), all)
    }

    private fun bestOfEachTier(all: List<ScoredStream>, debrids: List<DebridSlug>): Map<Tier, ScoredStream> {
        val out = mutableMapOf<Tier, ScoredStream>()
        for (s in all) if (s.tier !in out && StreamCached.isCached(s.parsed, debrids)) out[s.tier] = s
        for (s in all) if (s.tier !in out) out[s.tier] = s
        return out
    }

    private fun promote(current: ScoredStream?, all: List<ScoredStream>, debrids: List<DebridSlug>): ScoredStream? {
        if (current == null) return null
        val needCached = StreamCached.isCached(current.parsed, debrids)
        return all.takeWhile { pri(it) < pri(current) }
            .firstOrNull { !it.parsed.source.isTheaterCapture && (!needCached || StreamCached.isCached(it.parsed, debrids)) } ?: current
    }
}

/** JavaScript's `Number.MAX_SAFE_INTEGER`: after everything that has a place. */
internal const val MAX_SAFE = 9_007_199_254_740_991.0
