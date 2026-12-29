package app.harbor.core.streams

/** Reads fansub-style file names, `[Group] Title - 05 [1080p][ABCD1234].mkv`, which the general parser does not. */
object AnimeFilenames {
    internal class Fields {
        var animeTitle: String? = null
        var episodeNumber: Int? = null
        var episodeTitle: String? = null
        var season: Int? = null
        var year: Int? = null
        var releaseGroup: String? = null
        var resolution: Resolution? = null
        var fileChecksum: String? = null
        var isBatch = false
    }

    private val extensionAtEnd = Rx("""\.(mkv|mp4|m4v|avi|webm|mov|ts|wmv)$""", "i")
    private val videoName = Rx("""\.(mkv|mp4|m4v|avi|webm|mov|ts|wmv)\b""", "i")
    private val groupHead = Rx("""^\[([^\]]+)\]\s*""")
    private val resolutionRx = Rx("""\b(2160p|1080p|720p|480p|4k|uhd)\b""", "i")
    private val hashRx = Rx("""\[([0-9A-Fa-f]{8})\]""")
    private val seasonEp = Rx("""\b[Ss](\d{1,2})[\s._-]?[Ee](\d{1,4})\b""")
    private val seasonOnly = Rx("""\b(?:Season|S)[\s._-]?(\d{1,2})\b""", "i")
    private val yearRx = Rx("""(?:^|[^\d])((?:19|20)\d{2})(?:[^\d]|$)""")
    private val groupDash = Rx("""-([A-Za-z0-9_]+)(?:\.[a-z0-9]{2,4})?$""", "i")
    private val animeEp = Rx("""(?:^|[\s._-])(?:Ep?(?:isode)?[\s._-]?)?(\d{1,4})(?:v\d)?(?=\s*(?:\[|\(|$|[\s._-]))""", "i")
    private val batch = Rx("""\b(?:BATCH|COMPLETE|SEASON\s*PACK)\b""", "i")
    private val range = Rx("""\b(\d{1,4})\s*[-~]\s*(\d{1,4})\b""")
    private val brackets = Rx("""\[[^\]]*\]""")
    private val parens = Rx("""\([^)]*\)""")
    private val spaces = Rx("""\s+""")
    private val bracketEpisode = Rx("""\[(\d{1,3})(?:v\d)?\]""", "i")
    private val dashEpisode = Rx("""\s-\s(\d{1,4})(?:v\d)?(?:\s|$)""")
    private val digitsOnly = Rx("""^\d+$""")
    private val dotsAndUnderscores = Rx("""[._]+""")
    private val partBreak = Rx("""\s+\[""")

    private fun collapsed(s: String): String = JS.trim(spaces.replaceAll(s, " "))
    private fun number(m: RxMatch?): Int? = m?.get(1)?.toInt()

    internal fun parse(raw: String): Fields {
        val out = Fields()
        var working = extensionAtEnd.replaceFirst(raw, "")
        groupHead.firstMatch(working)?.let {
            out.releaseGroup = JS.trim(it[1]!!)
            working = working.substring(it.end)
        }
        hashRx.firstMatch(working)?.let {
            out.fileChecksum = JS.uppercased(it[1]!!)
            working = working.replaceRange(it.start, it.end, " ")
        }

        out.resolution = resolutionRx.firstMatch(working)?.let { StreamParser.mapResolution(it[1]) }
        out.year = number(yearRx.firstMatch(working))
        val both = seasonEp.firstMatch(working)
        out.season = number(both ?: seasonOnly.firstMatch(working))
        out.episodeNumber = both?.get(2)?.toInt() ?: number(bracketEpisode.firstMatch(working))

        val stripped = collapsed(parens.replaceAll(brackets.replaceAll(working, " "), " "))
        if (out.episodeNumber == null) out.episodeNumber = number(dashEpisode.firstMatch(stripped) ?: animeEp.firstMatch(stripped))
        if (out.releaseGroup == null) out.releaseGroup = groupDash.firstMatch(working)?.get(1)?.takeIf { !digitsOnly.test(it) }

        out.isBatch = batch.test(working) || range.firstMatch(stripped).let { m ->
            m != null && m[2]!!.toInt() - m[1]!!.toInt() >= 2 && m[2]!!.toInt() <= 999
        }
        out.animeTitle = extractTitle(stripped, out.episodeNumber)
        out.episodeTitle = extractEpisodeTitle(stripped, out.episodeNumber)
        return out
    }

    private fun extractTitle(stripped: String, episode: Int?): String? {
        var s = stripped
        if (episode != null) Rx.of("""\s-\s$episode(?:v\d)?(?:\s|$)""").firstMatch(s)?.let { if (it.start > 0) s = s.substring(0, it.start) }
        for (rx in listOf(seasonEp, seasonOnly, resolutionRx)) s = rx.replaceFirst(s, " ")
        s = collapsed(dotsAndUnderscores.replaceAll(extensionAtEnd.replaceFirst(s, ""), " "))
        return s.takeIf { it.length >= 2 }
    }

    private fun extractEpisodeTitle(stripped: String, episode: Int?): String? {
        val title = Rx.of("""\s-\s${episode ?: return null}(?:v\d)?\s+-\s+(.+)""").firstMatch(stripped)?.get(1) ?: return null
        val end = partBreak.firstMatch(title)?.start ?: title.length
        return JS.trim(title.substring(0, end)).takeIf { it.length >= 2 }
    }

    private fun filenameLine(s: ParsedStream): String? = sequenceOf(s.title, s.description, s.name).filterNotNull()
        .flatMap { StreamFilename.splitLines(it) }.map(JS::trim).firstOrNull(videoName::test)

    /** The same sources, with what the fansub naming says over what the general parser read. */
    fun enhance(streams: List<ParsedStream>): List<ParsedStream> = streams.map { s ->
        val filename = s.behaviorHints?.filename ?: filenameLine(s) ?: s.title ?: s.name ?: ""
        if (filename.isEmpty()) return@map s
        val r = parse(filename)
        val group = r.releaseGroup?.takeIf { it.isNotEmpty() }
        s.copy(
            parsedTitle = r.animeTitle ?: s.parsedTitle,
            episode = r.episodeNumber ?: s.episode,
            episodeTitle = r.episodeTitle ?: s.episodeTitle,
            season = r.season ?: s.season,
            year = r.year ?: s.year,
            releaseGroup = group ?: s.releaseGroup,
            releaseGroupNormalized = group?.let(StreamParser::normalizedGroup) ?: s.releaseGroupNormalized,
            resolution = r.resolution ?: s.resolution,
            animeHash = r.fileChecksum ?: s.animeHash,
            seasonPack = r.isBatch || s.seasonPack,
        )
    }
}
