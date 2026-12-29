package app.harbor.core.streams

/**
 * Whether an addon says a debrid service already holds a source. Each addon writes it its own way, so this
 * reads the marks of Torrentio, Comet, MediaFusion, StreamFusion, Jackettio, AIOStreams and ElfHosted.
 */
internal object StreamCacheFlags {
    // The marks: ⚡ 26A1, ⬇ 2B07, ⏳ 23F3, ✅ 2705, ❌ 274C, ☁ 2601, 🔻 1F53B, 🎫 1F3AB, 🎟 1F39F, 🚀 1F680, 🌩 1F329, 📫 1F4EB.
    private fun rx(p: String, f: String = "i") = Rx(p, f)

    private val tagged = DebridSlug.entries.map { it to rx("""\[${it.name}[+\u26A1]\]""") }
    private val taggedUncached = DebridSlug.entries.map { it to rx("""\[${it.name}(?:[\s\-]?download|\u2B07\uFE0F?|\u23F3)\]""") }
    private val jackettioBare = rx("""\[(RD|TB|AD|PM|DL|OC|ED|Putio)\]\s+(?:Jackettio|jackettio)\b""")
    private val streamfusionCached = rx("""^\u26A1instant""", "im")
    private val streamfusionService = rx("""^\u26A1instant\s*\n([^\n]+)""", "im")
    private val streamfusionUncachedService = rx("""^\u2B07\uFE0F?download\s*\n([^\n]+)""", "im")
    private val aioTorboxCached = rx("""\(Instant\b""")
    private val aioPrismCached = rx("""\u26A1\s*Ready\b""")
    private val aioPrismUncached = rx("""\u274C\s*Not\s+Ready\b""")
    private val aioGDriveCached = rx("""\u{1F3AB}""", "u")
    private val aioGDriveUncached = rx("""\u{1F39F}\uFE0F?""", "u")
    private val aioGenericCached = rx("""[\u{1F680}\u{1F329}\u{1F4EB}]|\bcached\b""", "iu")
    private val aioGenericUncached = rx("""\u2601\uFE0F?|\bUNCACHED\b""", "iu")
    private const val mediafusionService =
        "RD|TB|TRB|AD|PM|DL|OC|ED|ST|DBD|DB|PKP|PP|SDR|SAB|NZB|DAV|EN|NNTP|QB-WD|Putio|Offcloud|EasyDebrid"
    private val mediafusionCached = rx("""\b(?:$mediafusionService)\s*[+\u26A1\u2705]""", "iu")
    private val mediafusionUncached = rx("""\b(?:$mediafusionService)\s*[\u23F3\u2B07\u{1F53B}\u274C]""", "iu")
    private const val services =
        """(real[\s\-_]?debrid|realdebrid|rd|torbox|tb|all[\s\-_]?debrid|alldebrid|ad|premiumize|pm|debrid[\s\-_]?link|debridlink|dl)"""
    private val serviceCached = rx("""(?:\u26A1\uFE0F?|\u2705)\s*(?:cached(?:\s+on)?|instant(?:\s+on)?|ready(?:\s+on)?)?\s*$services""")
    private val serviceUncached = rx(
        """(?:\u23F3|\u2B07\uFE0F?|\u{1F53B}|\u274C)\s*(?:need[\s_-]?cache|need[\s_-]?to[\s_-]?cache|download(?:\s+via)?|not\s+ready|uncached(?:\s+on)?)?\s*$services""",
    )

    private val cometBinge = rx("""^comet\|([a-z\-]+)\|""")
    private val elfCache = rx("""\belf[\s\-_]?cache\b|cached\s+on\s+elfhosted""")

    private fun isInvisible(c: Char): Boolean = c in '\u200B'..'\u200D' || c == '\u2060' || c == '\uFEFF' || c == '\uFE0F'

    fun parse(rawText: Hay, bingeGroup: String?, addonName: String?, url: String?): Map<DebridSlug, Boolean> {
        val text = if (rawText.ascii || rawText.text.none(::isInvisible)) rawText else Hay(rawText.text.filterNot(::isInvisible))
        val out = mutableMapOf<DebridSlug, Boolean>()
        val denied = mutableSetOf<DebridSlug>()
        fun uncached(slug: DebridSlug?) {
            if (slug == null) return
            denied += slug
            out[slug] = false
        }
        fun cached(slug: DebridSlug?) {
            if (slug != null && slug !in denied) out[slug] = true
        }

        for ((slug, rx) in taggedUncached) if (rx.test(text)) uncached(slug)
        jackettioBare.firstMatch(text)?.let { uncached(serviceSlug(it[1]!!)) }
        streamfusionUncachedService.firstMatch(text)?.let { uncached(serviceSlug(JS.trim(it[1]!!))) }
        serviceUncached.firstMatch(text)?.let { uncached(serviceSlug(it[1]!!)) }
        val isAio = !addonName.isNullOrEmpty() && aioName.test(addonName)
        if (aioPrismUncached.test(text) || aioGDriveUncached.test(text) || mediafusionUncached.test(text) || (isAio && aioGenericUncached.test(text))) {
            uncached(templateSlug(text, bingeGroup, addonName))
        }

        for ((slug, rx) in tagged) if (rx.test(text)) cached(slug)
        streamfusionService.firstMatch(text)?.let { cached(serviceSlug(JS.trim(it[1]!!))) }
        serviceCached.firstMatch(text)?.let { cached(serviceSlug(it[1]!!)) }
        if (aioPrismCached.test(text) || aioTorboxCached.test(text) || aioGDriveCached.test(text) || streamfusionCached.test(text) ||
            mediafusionCached.test(text) || (isAio && aioGenericCached.test(text))
        ) {
            cached(templateSlug(text, bingeGroup, addonName))
        }

        if (!url.isNullOrEmpty() && !addonName.isNullOrEmpty() && httpUrl.test(url) && (debridUrl.test(url) || isDebridAwareAddon(addonName))) {
            cached(addonNameSlug(addonName))
        }

        val isElfHosted = (!url.isNullOrEmpty() && elfName.test(url)) || (!addonName.isNullOrEmpty() && elfName.test(addonName))
        if (isElfHosted && elfCache.test(text)) {
            val fromBinge = bingeGroup?.let(::cometService)
            for (slug in fromBinge?.let(::listOf) ?: DebridSlug.entries) out[slug] = true
        }
        return out
    }

    private val aioName = rx("aiostreams")
    private val elfName = rx("elfhosted")
    private val httpUrl = rx("""^https?:\/\/""")
    private val debridUrl = rx("(?:realdebrid|real-debrid|torbox|alldebrid|premiumize|debridlink|debrid-link|elfhosted)")
    private val debridAware = rx("(?:mediafusion|comet|torrentio|aiostreams|knightcrawler|jackettio|streamfusion|easynews)")

    private fun templateSlug(text: Hay, bingeGroup: String?, addonName: String?): DebridSlug? =
        bingeGroup?.let(::cometService) ?: mediafusionAbbrevSlug(text) ?: addonNameSlug(addonName)

    private val abbrevs = listOf(
        rx("""\bTRB\b""") to DebridSlug.tb, rx("""\bTorBox\b""") to DebridSlug.tb, rx("""\bTB\b(?!\w)""") to DebridSlug.tb,
        rx("""\bReal[\s\-]?Debrid\b""") to DebridSlug.rd, rx("""\bRD\b(?!\w)""") to DebridSlug.rd,
        rx("""\bAllDebrid\b""") to DebridSlug.ad, rx("""\bAD\b(?!\w)""") to DebridSlug.ad,
        rx("""\bPremiumize\b""") to DebridSlug.pm, rx("""\bPM\b(?!\w)""") to DebridSlug.pm,
        rx("""\bDebrid[\s\-]?Link\b""") to DebridSlug.dl, rx("""\bDL\b(?!\w)""") to DebridSlug.dl,
    )

    private fun mediafusionAbbrevSlug(text: Hay): DebridSlug? = abbrevs.firstOrNull { it.first.test(text) }?.second

    private val nameSlugs = listOf(
        rx("torbox|trb", "") to DebridSlug.tb, rx("""real[\s\-]?debrid|\brd\b""", "") to DebridSlug.rd,
        rx("""all[\s\-]?debrid|\bad\b""", "") to DebridSlug.ad, rx("""premiumize|\bpm\b""", "") to DebridSlug.pm,
        rx("""debrid[\s\-]?link|\bdl\b""", "") to DebridSlug.dl,
    )

    private fun addonNameSlug(name: String?): DebridSlug? {
        if (name.isNullOrEmpty()) return null
        val lower = JS.lowercased(name)
        return nameSlugs.firstOrNull { it.first.test(lower) }?.second
    }

    private fun isDebridAwareAddon(name: String): Boolean = debridAware.test(name)

    private fun cometService(bingeGroup: String): DebridSlug? = when (cometBinge.firstMatch(bingeGroup)?.get(1)?.let(JS::lowercased)) {
        "realdebrid", "real-debrid", "rd" -> DebridSlug.rd
        "torbox", "tb" -> DebridSlug.tb
        "alldebrid", "ad" -> DebridSlug.ad
        "premiumize", "pm" -> DebridSlug.pm
        "debridlink", "debrid-link", "dl" -> DebridSlug.dl
        else -> null
    }

    private fun serviceSlug(s: String): DebridSlug? = when (JS.lowercased(s).filterNot { it == '-' || JS.isWhiteSpace(it) }) {
        "realdebrid", "rd" -> DebridSlug.rd
        "torbox", "tb" -> DebridSlug.tb
        "alldebrid", "ad" -> DebridSlug.ad
        "premiumize", "pm" -> DebridSlug.pm
        "debridlink", "dl" -> DebridSlug.dl
        else -> null
    }
}
